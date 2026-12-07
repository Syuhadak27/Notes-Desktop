#!/usr/bin/env python3
"""Generate macOS/MyNote.xcodeproj from the files on disk.

Keeps the Xcode project in sync with Sources/ without Xcode installed.
Deterministic IDs (md5) make regeneration stable and diff-friendly.

Usage: python3 scripts/generate-xcodeproj.py
"""
import hashlib
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MACOS = os.path.join(ROOT, "macOS")
SOURCES = os.path.join(MACOS, "Sources")
APPMAIN = os.path.join(MACOS, "AppMain")
RESOURCES = os.path.join(MACOS, "Resources")
PROJECT_DIR = os.path.join(MACOS, "MyNote.xcodeproj")

TARGET_NAME = "MyNote"
BUNDLE_ID = "com.catatan.macos"
DEPLOYMENT_TARGET = "13.0"
MARKETING_VERSION = "1.0.0"
BUILD_NUMBER = "1"


def oid(*parts: str) -> str:
    return hashlib.md5("|".join(parts).encode()).hexdigest()[:24].upper()


def collect_swift(base: str):
    out = []
    for dirpath, _dirnames, filenames in os.walk(base):
        for name in sorted(filenames):
            if name.endswith(".swift"):
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, base)
                out.append(rel)
    return sorted(out)


class Project:
    def __init__(self):
        self.file_refs = []      # (id, {attrs})
        self.build_files = []    # (id, file_ref_id)
        self.groups = []         # (id, {attrs})
        self.sections = {}

    def emit(self):
        lines = []
        lines.append("// !$*UTF8*$!")
        lines.append("{")
        lines.append("\tarchiveVersion = 1;")
        lines.append("\tclasses = {")
        lines.append("\t};")
        lines.append("\tobjectVersion = 56;")
        lines.append("\tobjects = {")

        def section(title, entries):
            lines.append("")
            lines.append(f"/* Begin {title} section */")
            for entry in entries:
                lines.append(entry)
            lines.append(f"/* End {title} section */")

        # PBXBuildFile
        entries = []
        for bid, fid in self.build_files:
            entries.append(f"\t\t{bid} /* build */ = {{isa = PBXBuildFile; fileRef = {fid} /* file */; }};")
        section("PBXBuildFile", entries)

        # PBXFileReference
        entries = []
        for fid, attrs in self.file_refs:
            parts = [f"isa = PBXFileReference;"]
            for key in ("explicitFileType", "lastKnownFileType", "includeInIndex", "path", "sourceTree", "name"):
                if key in attrs:
                    parts.append(f"{key} = {attrs[key]};")
            entries.append(f"\t\t{fid} /* {attrs.get('display', attrs.get('path', ''))} */ = {{{' '.join(parts)} }};")
        section("PBXFileReference", entries)

        # PBXFrameworksBuildPhase
        section("PBXFrameworksBuildPhase", [
            f"\t\t{self.frameworks_phase} /* Frameworks */ = {{",
            "\t\t\tisa = PBXFrameworksBuildPhase;",
            "\t\t\tbuildActionMask = 2147483647;",
            "\t\t\tfiles = (",
            "\t\t\t);",
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;",
            "\t\t};",
        ])

        # PBXGroup
        entries = []
        for gid, attrs in self.groups:
            entries.append(f"\t\t{gid} /* {attrs['name']} */ = {{")
            entries.append("\t\t\tisa = PBXGroup;")
            entries.append("\t\t\tchildren = (")
            for child in attrs["children"]:
                entries.append(f"\t\t\t\t{child},")
            entries.append("\t\t\t);")
            if attrs.get("path"):
                entries.append(f"\t\t\tpath = {attrs['path']};")
            entries.append('\t\t\tsourceTree = "<group>";')
            entries.append("\t\t};")
        section("PBXGroup", entries)

        # PBXNativeTarget
        section("PBXNativeTarget", [
            f"\t\t{self.target} /* {TARGET_NAME} */ = {{",
            "\t\t\tisa = PBXNativeTarget;",
            f"\t\t\tbuildConfigurationList = {self.target_config_list} /* Build configuration list for PBXNativeTarget \"{TARGET_NAME}\" */;",
            "\t\t\tbuildPhases = (",
            f"\t\t\t\t{self.sources_phase} /* Sources */,",
            f"\t\t\t\t{self.frameworks_phase} /* Frameworks */,",
            f"\t\t\t\t{self.resources_phase} /* Resources */,",
            "\t\t\t);",
            "\t\t\tbuildRules = (",
            "\t\t\t);",
            "\t\t\tdependencies = (",
            "\t\t\t);",
            f"\t\t\tname = {TARGET_NAME};",
            f"\t\t\tproductName = {TARGET_NAME};",
            f"\t\t\tproductReference = {self.app_ref} /* {TARGET_NAME}.app */;",
            "\t\t\tproductType = \"com.apple.product-type.application\";",
            "\t\t};",
        ])

        # PBXProject
        section("PBXProject", [
            f"\t\t{self.project} /* Project object */ = {{",
            "\t\t\tisa = PBXProject;",
            "\t\t\tattributes = {",
            "\t\t\t\tBuildIndependentTargetsInParallel = 1;",
            "\t\t\t\tLastSwiftUpdateCheck = 1500;",
            "\t\t\t\tLastUpgradeCheck = 1500;",
            "\t\t\t\tTargetAttributes = {",
            f"\t\t\t\t\t{self.target} = {{",
            "\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;",
            "\t\t\t\t\t};",
            "\t\t\t\t};",
            "\t\t\t};",
            f"\t\t\tbuildConfigurationList = {self.project_config_list} /* Build configuration list for PBXProject \"{TARGET_NAME}\" */;",
            "\t\t\tcompatibilityVersion = \"Xcode 14.0\";",
            "\t\t\tdevelopmentRegion = id;",
            "\t\t\thasScannedForEncodings = 0;",
            "\t\t\tknownRegions = (",
            "\t\t\t\tid,",
            "\t\t\t\ten,",
            "\t\t\t\tBase,",
            "\t\t\t);",
            f"\t\t\tmainGroup = {self.main_group};",
            f"\t\t\tproductRefGroup = {self.products_group} /* Products */;",
            "\t\t\tprojectDirPath = \"\";",
            "\t\t\tprojectRoot = \"\";",
            "\t\t\ttargets = (",
            f"\t\t\t\t{self.target} /* {TARGET_NAME} */,",
            "\t\t\t);",
            "\t\t};",
        ])

        # PBXResourcesBuildPhase
        res_files = [f"\t\t\t\t{bid} /* Assets.xcassets in Resources */," for bid, fid in self.build_files
                     if self.resource_build_ids.get(fid)]
        section("PBXResourcesBuildPhase", [
            f"\t\t{self.resources_phase} /* Resources */ = {{",
            "\t\t\tisa = PBXResourcesBuildPhase;",
            "\t\t\tbuildActionMask = 2147483647;",
            "\t\t\tfiles = (",
            *res_files,
            "\t\t\t);",
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;",
            "\t\t};",
        ])

        # PBXSourcesBuildPhase
        src_files = [f"\t\t\t\t{bid} /* {name} in Sources */," for bid, name in self.source_build_entries]
        section("PBXSourcesBuildPhase", [
            f"\t\t{self.sources_phase} /* Sources */ = {{",
            "\t\t\tisa = PBXSourcesBuildPhase;",
            "\t\t\tbuildActionMask = 2147483647;",
            "\t\t\tfiles = (",
            *src_files,
            "\t\t\t);",
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;",
            "\t\t};",
        ])

        # XCBuildConfiguration
        entries = []
        for cid, name, settings in self.build_configs:
            entries.append(f"\t\t{cid} /* {name} */ = {{")
            entries.append("\t\t\tisa = XCBuildConfiguration;")
            entries.append("\t\t\tbuildSettings = {")
            for key in sorted(settings):
                entries.append(f"\t\t\t\t{key} = {settings[key]};")
            entries.append("\t\t\t};")
            entries.append(f"\t\t\tname = {name};")
            entries.append("\t\t};")
        section("XCBuildConfiguration", entries)

        # XCConfigurationList
        section("XCConfigurationList", [
            f"\t\t{self.project_config_list} /* Build configuration list for PBXProject \"{TARGET_NAME}\" */ = {{",
            "\t\t\tisa = XCConfigurationList;",
            "\t\t\tbuildConfigurations = (",
            f"\t\t\t\t{self.project_debug} /* Debug */,",
            f"\t\t\t\t{self.project_release} /* Release */,",
            "\t\t\t);",
            "\t\t\tdefaultConfigurationIsVisible = 0;",
            "\t\t\tdefaultConfigurationName = Release;",
            "\t\t};",
            f"\t\t{self.target_config_list} /* Build configuration list for PBXNativeTarget \"{TARGET_NAME}\" */ = {{",
            "\t\t\tisa = XCConfigurationList;",
            "\t\t\tbuildConfigurations = (",
            f"\t\t\t\t{self.target_debug} /* Debug */,",
            f"\t\t\t\t{self.target_release} /* Release */,",
            "\t\t\t);",
            "\t\t\tdefaultConfigurationIsVisible = 0;",
            "\t\t\tdefaultConfigurationName = Release;",
            "\t\t};",
        ])

        lines.append("\t};")
        lines.append(f"\trootObject = {self.project} /* Project object */;")
        lines.append("}")
        return "\n".join(lines) + "\n"


def main():
    swift_files = collect_swift(SOURCES)
    appmain_files = collect_swift(APPMAIN)
    if not swift_files:
        sys.exit("no Swift sources found")

    p = Project()
    p.project = oid("project")
    p.target = oid("target")
    p.main_group = oid("group", "main")
    p.products_group = oid("group", "Products")
    p.project_config_list = oid("configlist", "project")
    p.target_config_list = oid("configlist", "target")
    p.project_debug = oid("config", "project", "Debug")
    p.project_release = oid("config", "project", "Release")
    p.target_debug = oid("config", "target", "Debug")
    p.target_release = oid("config", "target", "Release")
    p.sources_phase = oid("phase", "sources")
    p.frameworks_phase = oid("phase", "frameworks")
    p.resources_phase = oid("phase", "resources")

    # Product reference
    p.app_ref = oid("fileref", "MyNote.app")
    p.file_refs.append((p.app_ref, {
        "explicitFileType": "wrapper.application",
        "includeInIndex": "0",
        "path": "MyNote.app",
        "sourceTree": "BUILT_PRODUCTS_DIR",
        "display": "MyNote.app",
    }))

    p.source_build_entries = []
    p.resource_build_ids = {}

    def add_file(group_children, rel_path, base_label, is_source=True):
        fid = oid("fileref", base_label, rel_path)
        bid = oid("build", base_label, rel_path)
        ext = os.path.splitext(rel_path)[1]
        file_type = "sourcecode.swift" if ext == ".swift" else "folder.assetcatalog"
        p.file_refs.append((fid, {
            "lastKnownFileType": file_type,
            "path": rel_path,
            "sourceTree": "<group>",
            "display": os.path.basename(rel_path),
        }))
        p.build_files.append((bid, fid))
        group_children.append(fid)
        if is_source:
            p.source_build_entries.append((bid, os.path.basename(rel_path)))
        else:
            p.resource_build_ids[fid] = True
        return fid

    # Sources: one flat group per top folder, preserving relative paths.
    top_dirs = {}
    for rel in swift_files:
        top = rel.split(os.sep)[0]
        top_dirs.setdefault(top, []).append(rel)

    sources_group_id = oid("group", "Sources")
    source_children = []
    for top in sorted(top_dirs):
        sub_id = oid("group", "Sources", top)
        sub_children = []
        for rel in top_dirs[top]:
            rel_from_top = rel.split(os.sep, 1)[1] if os.sep in rel else os.path.basename(rel)
            add_file(sub_children, rel_from_top, f"Sources/{top}")
        # If files are directly in the top folder, use a flat group without path.
        p.groups.append((sub_id, {"name": top, "path": top, "children": sub_children}))
        source_children.append(sub_id)
    p.groups.append((sources_group_id, {"name": "Sources", "path": "Sources", "children": source_children}))

    # AppMain group
    appmain_group_id = oid("group", "AppMain")
    appmain_children = []
    for rel in appmain_files:
        add_file(appmain_children, rel, "AppMain")
    p.groups.append((appmain_group_id, {"name": "AppMain", "path": "AppMain", "children": appmain_children}))

    # Resources group
    resources_group_id = oid("group", "Resources")
    resources_children = []
    assets_id = add_file(resources_children, "Assets.xcassets", "Resources", is_source=False)
    for name in ("Info.plist", "MyNote.entitlements"):
        fid = oid("fileref", "Resources", name)
        p.file_refs.append((fid, {
            "lastKnownFileType": "text.plist.xml" if name.endswith("plist") else "text.plist.entitlements",
            "path": name,
            "sourceTree": "<group>",
            "display": name,
        }))
        resources_children.append(fid)
    p.groups.append((resources_group_id, {"name": "Resources", "path": "Resources", "children": resources_children}))

    p.groups.append((p.products_group, {"name": "Products", "children": [p.app_ref]}))

    p.groups.insert(0, (p.main_group, {
        "name": "MyNote",
        "children": [sources_group_id, appmain_group_id, resources_group_id, p.products_group],
    }))

    # Build settings (mirroring a standard Xcode macOS app target)
    project_common = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "COPY_PHASE_STRIP": "NO",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "MACOSX_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
        "SDKROOT": "macosx",
        "SWIFT_VERSION": "5.0",
    }
    project_debug = dict(project_common)
    project_debug.update({
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": "YES",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": '(\n\t\t\t\t\t"DEBUG=1",\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t)',
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": "YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
    })
    project_release = dict(project_common)
    project_release.update({
        "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"',
        "ENABLE_NS_ASSERTIONS": "NO",
        "MTL_ENABLE_DEBUG_INFO": "NO",
        "SWIFT_COMPILATION_MODE": "wholemodule",
    })

    target_common = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CODE_SIGN_ENTITLEMENTS": "Resources/MyNote.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "COMBINE_HIDPI_IMAGES": "YES",
        "CURRENT_PROJECT_VERSION": BUILD_NUMBER,
        "ENABLE_HARDENED_RUNTIME": "YES",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "Resources/Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/../Frameworks",\n\t\t\t\t)',
        "MARKETING_VERSION": MARKETING_VERSION,
        "OTHER_LDFLAGS": '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"-lsqlite3",\n\t\t\t\t)',
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": '"$(TARGET_NAME)"',
        "SWIFT_EMIT_LOC_STRINGS": "YES",
    }
    target_debug = dict(target_common)
    target_debug.update({"SWIFT_OPTIMIZATION_LEVEL": '"-Onone"'})
    target_release = dict(target_common)

    p.build_configs = [
        (p.project_debug, "Debug", project_debug),
        (p.project_release, "Release", project_release),
        (p.target_debug, "Debug", target_debug),
        (p.target_release, "Release", target_release),
    ]

    text = p.emit()

    # Write project
    if os.path.exists(PROJECT_DIR):
        shutil.rmtree(PROJECT_DIR)
    os.makedirs(os.path.join(PROJECT_DIR, "project.xcworkspace"))
    os.makedirs(os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes"))
    with open(os.path.join(PROJECT_DIR, "project.pbxproj"), "w") as f:
        f.write(text)
    with open(os.path.join(PROJECT_DIR, "project.xcworkspace", "contents.xcworkspacedata"), "w") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<Workspace\n   version = "1.0">\n'
                '   <FileRef\n      location = "self:">\n   </FileRef>\n</Workspace>\n')

    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{p.target}"
               BuildableName = "{TARGET_NAME}.app"
               BlueprintName = "{TARGET_NAME}"
               ReferencedContainer = "container:{TARGET_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{p.target}"
            BuildableName = "{TARGET_NAME}.app"
            BlueprintName = "{TARGET_NAME}"
            ReferencedContainer = "container:{TARGET_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{p.target}"
            BuildableName = "{TARGET_NAME}.app"
            BlueprintName = "{TARGET_NAME}"
            ReferencedContainer = "container:{TARGET_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
'''
    with open(os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes", f"{TARGET_NAME}.xcscheme"), "w") as f:
        f.write(scheme)

    print(f"Generated {PROJECT_DIR}")
    print(f"  {len(swift_files) + len(appmain_files)} Swift files")


if __name__ == "__main__":
    main()
