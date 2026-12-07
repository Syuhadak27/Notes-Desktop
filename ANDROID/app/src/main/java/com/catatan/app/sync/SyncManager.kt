package com.catatan.app.sync

import android.content.Context
import com.catatan.app.BuildConfig
import com.catatan.app.auth.AuthManager
import com.catatan.app.data.AppSettings
import com.catatan.app.data.Category
import com.catatan.app.data.Note
import com.catatan.app.data.Repo
import com.catatan.app.data.Revision
import com.catatan.app.data.Store
import com.google.firebase.database.DataSnapshot
import com.google.firebase.database.FirebaseDatabase
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer

/* ============================================================
   SyncManager — Realtime Database saja (tanpa Cloud Storage).

   Semua data berada di bawah /users/{uid}. Akses dijaga rules
   Firebase (auth.uid === uid), jadi akun lain tidak bisa membaca.
   Konflik diselesaikan per-item: nilai dengan updatedAt/createdAt
   terbaru yang menang. Catatan terhapus memakai tombstone (isDeleted).

   Gambar/audio sengaja tidak disinkronkan: file media tetap lokal
   di perangkat masing-masing (folder media-<uid>).
   ============================================================ */

class SyncManager(
    context: Context,
    private val repo: Repo,
    private val authManager: AuthManager
) {

    sealed class SyncState {
        data object Idle : SyncState()
        data object Syncing : SyncState()
        data class Success(val at: Long) : SyncState()
        data class Error(val message: String) : SyncState()
    }

    private val prefs = context.applicationContext
        .getSharedPreferences("catatan-sync", Context.MODE_PRIVATE)

    var autoSync: Boolean
        get() = prefs.getBoolean("auto_sync", true)
        set(value) { prefs.edit().putBoolean("auto_sync", value).apply() }

    private val _state = MutableStateFlow<SyncState>(SyncState.Idle)
    val state: StateFlow<SyncState> = _state.asStateFlow()

    private val database by lazy { FirebaseDatabase.getInstance(BuildConfig.FIREBASE_DATABASE_URL) }
    private val mutex = Mutex()

    /* Cache decode per item: raw JSON -> objek. Revisi bisa sangat besar, jadi
       tidak perlu di-decode ulang setiap auto-sync bila isinya tidak berubah. */
    private val noteCache = HashMap<String, Pair<String, Note>>()
    private val categoryCache = HashMap<String, Pair<String, Category>>()
    private val revisionCache = HashMap<String, Pair<String, Revision>>()

    /** Tarik data cloud, gabungkan dengan lokal, lalu dorong yang lebih baru. */
    suspend fun syncNow(): Result<Unit> {
        val uid = authManager.currentUid
            ?: return Result.failure(IllegalStateException("Belum masuk dengan Google"))
        return withContext(Dispatchers.IO) {
            mutex.withLock {
                _state.value = SyncState.Syncing
                runCatching {
                    runCatching { syncData(uid) }
                        .onFailure { throw IllegalStateException("Database: ${it.message}", it) }
                    _state.value = SyncState.Success(System.currentTimeMillis())
                }.onFailure { e ->
                    _state.value = SyncState.Error(e.message ?: "Gagal sinkronisasi")
                }
            }
        }
    }

    /** Hapus salinan cloud akun ini. */
    suspend fun deleteRemoteData(): Result<Unit> {
        val uid = authManager.currentUid
            ?: return Result.failure(IllegalStateException("Belum masuk dengan Google"))
        return withContext(Dispatchers.IO) {
            runCatching {
                database.reference.child("users").child(uid).removeValue().await()
                _state.value = SyncState.Idle
            }.onFailure { e ->
                _state.value = SyncState.Error(e.message ?: "Gagal menghapus data cloud")
            }
        }
    }

    fun stop() { _state.value = SyncState.Idle }

    /* ----------------------------------------------------------
       Data (notes / categories / revisions / settings)
       ---------------------------------------------------------- */

    private suspend fun syncData(uid: String) {
        val snapshot = database.reference.child("users").child(uid).get().await()

        val local = repo.current
        val tombstones = local.tombstones

        // Item yang dihapus permanen tidak boleh ditarik kembali dari cloud.
        fun <T : Any> dropDeleted(map: Map<String, T>, kind: String): Map<String, T> =
            map.filterKeys { id -> tombstones.none { it.kind == kind && it.id == id } }

        val remoteNotes =
            dropDeleted(decodeChildren(snapshot.child("notes"), Note.serializer(), noteCache), "note")
        val remoteCategories = dropDeleted(
            decodeChildren(snapshot.child("categories"), Category.serializer(), categoryCache),
            "category"
        )
        val remoteRevisions = dropDeleted(
            decodeChildren(snapshot.child("revisions"), Revision.serializer(), revisionCache),
            "revision"
        )
        val remoteSettings = snapshot.child("settings").getValue(String::class.java)
            ?.let { raw -> runCatching { repo.json.decodeFromString(AppSettings.serializer(), raw) }.getOrNull() }

        val mergedNotes = mergeById(
            local.notes, remoteNotes.values.toList(),
            { it.id }, { it.updatedAt }
        )
        val mergedCategories = mergeById(
            local.categories, remoteCategories.values.toList(),
            { it.id }, { it.updatedAt }
        )
        val mergedRevisions = mergeById(
            local.revisions, remoteRevisions.values.toList(),
            { it.id }, { it.createdAt }
        )
        val mergedSettings = when {
            remoteSettings == null -> local.settings
            remoteSettings.settingsUpdatedAt > local.settings.settingsUpdatedAt -> remoteSettings
            else -> local.settings
        }

        val merged = Store(
            notes = mergedNotes,
            categories = mergedCategories,
            revisions = mergedRevisions,
            settings = mergedSettings,
            tombstones = tombstones
        )
        if (merged != local) repo.replaceAll(merged)

        // Dorong hanya item yang berbeda dari cloud (local menang atau belum ada).
        val updates = mutableMapOf<String, Any?>()
        mergedNotes.forEach { item ->
            if (remoteNotes[item.id] != item) {
                updates["notes/${item.id}"] = repo.json.encodeToString(Note.serializer(), item)
            }
        }
        mergedCategories.forEach { item ->
            if (remoteCategories[item.id] != item) {
                updates["categories/${item.id}"] =
                    repo.json.encodeToString(Category.serializer(), item)
            }
        }
        mergedRevisions.forEach { item ->
            if (remoteRevisions[item.id] != item) {
                updates["revisions/${item.id}"] =
                    repo.json.encodeToString(Revision.serializer(), item)
            }
        }
        if (remoteSettings != mergedSettings) {
            updates["settings"] = repo.json.encodeToString(AppSettings.serializer(), mergedSettings)
        }
        // null = hapus key di Realtime Database.
        tombstones.forEach { t ->
            val root = when (t.kind) {
                "note" -> "notes"
                "category" -> "categories"
                "revision" -> "revisions"
                else -> return@forEach
            }
            updates["$root/${t.id}"] = null
        }
        if (updates.isNotEmpty()) {
            database.reference.child("users").child(uid).updateChildren(updates).await()
        }
        if (tombstones.isNotEmpty()) repo.clearTombstones(tombstones)
    }

    private fun <T : Any> decodeChildren(
        parent: DataSnapshot,
        serializer: KSerializer<T>,
        cache: MutableMap<String, Pair<String, T>>
    ): Map<String, T> {
        val out = linkedMapOf<String, T>()
        parent.children.forEach { snap ->
            val key = snap.key ?: return@forEach
            val raw = snap.getValue(String::class.java) ?: return@forEach
            val cached = cache[key]
            val item = if (cached?.first == raw) cached.second
            else runCatching { repo.json.decodeFromString(serializer, raw) }.getOrNull()
            if (item != null) {
                if (cached?.first != raw) cache[key] = raw to item
                out[key] = item
            }
        }
        return out
    }

    private fun <T> mergeById(
        local: List<T>,
        remote: List<T>,
        id: (T) -> String,
        time: (T) -> Long
    ): List<T> {
        val map = linkedMapOf<String, T>()
        remote.forEach { map[id(it)] = it }
        local.forEach { item ->
            val key = id(item)
            val existing = map[key]
            // Remote menang pada timestamp sama agar dua perangkat konvergen.
            if (existing == null || time(item) > time(existing)) map[key] = item
        }
        return map.values.toList()
    }
}
