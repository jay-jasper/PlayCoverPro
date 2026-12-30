#!/usr/bin/env python3
"""
Deterministic helper to register new Swift source files into an Xcode .pbxproj
target under a named subgroup without requiring external Ruby/Python gems.
Idempotent: running multiple times will never duplicate entries.
"""
import hashlib
import os
import re
import sys


def stable_uuid(seed: str) -> str:
    return hashlib.md5(seed.encode("utf-8")).hexdigest()[:24].upper()


def add_files_to_pbxproj(pbxproj_path: str, target_name: str, group_name: str, base_rel_dir: str, rel_files: list[str]):
    with open(pbxproj_path, "r", encoding="utf-8") as f:
        content = f.read()

    # Find target's PBXSourcesBuildPhase UUID
    target_pattern = re.compile(
        r"([A-F0-9]{24}) /\* " + re.escape(target_name) + r" \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);",
        re.DOTALL,
    )
    target_match = target_pattern.search(content)
    if not target_match:
        raise RuntimeError(f"Target {target_name} not found in {pbxproj_path}")

    phases_block = target_match.group(2)
    sources_phase_match = re.search(r"([A-F0-9]{24}) /\* Sources \*/", phases_block)
    if not sources_phase_match:
        raise RuntimeError(f"Sources build phase not found for target {target_name}")
    sources_phase_id = sources_phase_match.group(1)

    # Find the main group matching target_name (e.g. PlayTools or PlayCover)
    main_group_pattern = re.compile(
        r"([A-F0-9]{24}) /\* " + re.escape(target_name) + r" \*/ = \{\s*isa = PBXGroup;\s*children = \((.*?)\);",
        re.DOTALL,
    )
    main_group_match = main_group_pattern.search(content)
    if not main_group_match:
        raise RuntimeError(f"Main group {target_name} not found in {pbxproj_path}")
    main_group_id = main_group_match.group(1)

    # Ensure Pro group exists
    pro_group_id = stable_uuid(f"{target_name}:group:{group_name}")
    if f"{pro_group_id} /* {group_name} */ = {{" not in content:
        # Insert group into PBXGroup section
        group_entry = (
            f"\t\t{pro_group_id} /* {group_name} */ = {{\n"
            f"\t\t\tisa = PBXGroup;\n"
            f"\t\t\tchildren = (\n"
            f"\t\t\t);\n"
            f"\t\t\tpath = {group_name};\n"
            f"\t\t\tsourceTree = \"<group>\";\n"
            f"\t\t}};\n"
        )
        content = content.replace("/* End PBXGroup section */", group_entry + "/* End PBXGroup section */", 1)

        # Add Pro group reference to main group's children
        def add_group_child(m):
            return m.group(1) + f"\n\t\t\t\t{pro_group_id} /* {group_name} */," + m.group(2)

        content = re.sub(
            r"(" + re.escape(main_group_id) + r" /\* " + re.escape(target_name) + r" \*/ = \{\s*isa = PBXGroup;\s*children = \()(.*?\);)",
            add_group_child,
            content,
            count=1,
            flags=re.DOTALL,
        )

    added_count = 0
    for rel_path in rel_files:
        # rel_path is relative to base_rel_dir (e.g., "ProConfig.swift" or "Sources/SourceEngine.swift")
        filename = os.path.basename(rel_path)
        file_ref_id = stable_uuid(f"{target_name}:fileref:{group_name}/{rel_path}")
        build_file_id = stable_uuid(f"{target_name}:buildfile:{group_name}/{rel_path}")

        if f"{file_ref_id} /* {filename} */" in content:
            continue

        # 1. PBXBuildFile
        build_entry = (
            f"\t\t{build_file_id} /* {filename} in Sources */ = "
            f"{{isa = PBXBuildFile; fileRef = {file_ref_id} /* {filename} */; }};\n"
        )
        content = content.replace(
            "/* End PBXBuildFile section */",
            build_entry + "/* End PBXBuildFile section */",
            1,
        )

        # 2. PBXFileReference (path relative to Pro group)
        ref_entry = (
            f"\t\t{file_ref_id} /* {filename} */ = "
            f"{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = \"{filename}\"; path = \"{rel_path}\"; sourceTree = \"<group>\"; }};\n"
        )
        content = content.replace(
            "/* End PBXFileReference section */",
            ref_entry + "/* End PBXFileReference section */",
            1,
        )

        # 3. Add to Pro group children
        def add_file_to_group(m):
            return m.group(1) + f"\n\t\t\t\t{file_ref_id} /* {filename} */," + m.group(2)

        content = re.sub(
            r"(" + re.escape(pro_group_id) + r" /\* " + re.escape(group_name) + r" \*/ = \{\s*isa = PBXGroup;\s*children = \()(.*?\);)",
            add_file_to_group,
            content,
            count=1,
            flags=re.DOTALL,
        )

        # 4. Add to Sources build phase
        def add_to_sources(m):
            return m.group(1) + f"\n\t\t\t\t{build_file_id} /* {filename} in Sources */," + m.group(2)

        content = re.sub(
            r"(" + re.escape(sources_phase_id) + r" /\* Sources \*/ = \{\s*isa = PBXSourcesBuildPhase;.*?files = \()(.*?\);)",
            add_to_sources,
            content,
            count=1,
            flags=re.DOTALL,
        )
        added_count += 1

    with open(pbxproj_path, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"Synced {added_count} new files into {target_name} ({pbxproj_path})")


if __name__ == "__main__":
    if len(sys.argv) < 5:
        print("Usage: sync_xcodeproj.py <pbxproj> <target> <group> <dir>")
        sys.exit(1)
    pbxproj, target, group, scan_dir = sys.argv[1:5]
    swift_files = []
    for root, _, files in os.walk(scan_dir):
        for fn in sorted(files):
            if fn.endswith(".swift"):
                full = os.path.join(root, fn)
                swift_files.append(os.path.relpath(full, scan_dir))
    swift_files.sort()
    add_files_to_pbxproj(pbxproj, target, group, scan_dir, swift_files)
