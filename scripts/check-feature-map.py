#!/usr/bin/env python3
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAP_PATH = ROOT / "FEATURE_MAP.md"
SECTIONS = [
    "Invariants",
    "Wiring",
    "Feature index",
    "Where to change X",
    "Sops key owners",
]
PARENTS = [
    "configurations/common/server.nix",
    "configurations/common/workstation.nix",
    "home/zircon.nix",
]
WIRING_HEADER = ["Output", "Software", "Hardware", "Imports", "specialArgs"]
FEATURE_HEADER = ["Feature", "Files", "Anchor"]
WHERE_HEADER = ["Task", "Edit", "Also touch"]
SOPS_HEADER = ["Key", "File"]


def tokens_of(cell):
    if cell.strip() == "":
        return []
    found = re.findall(r"`([^`]*)`", cell)
    rebuilt = " ".join("`%s`" % item for item in found)
    if rebuilt != cell.strip():
        return None
    return found


def table_parts(lines):
    header = None
    separators = 0
    data = []
    for line in lines:
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells and all(re.fullmatch(r":?-{3,}:?", cell) for cell in cells):
            separators += 1
            continue
        if header is None:
            header = cells
        else:
            data.append(cells)
    return header, separators, data


def split_sections(lines):
    indexes = [index for index, line in enumerate(lines) if line.startswith("## ")]
    names = [lines[index][3:].strip() for index in indexes]
    chunks = []
    for number, index in enumerate(indexes):
        end = indexes[number + 1] if number + 1 < len(indexes) else len(lines)
        chunks.append(lines[index + 1 : end])
    return names, chunks


def nix_imports(nix_path):
    text = nix_path.read_text(encoding="utf-8")
    found = []
    pattern = r"(?:import\s+)?((?:\.\./|\./)[A-Za-z0-9_./-]+\.nix)"
    for match in re.finditer(pattern, text):
        resolved = (nix_path.parent / match.group(1)).resolve()
        found.append(resolved.relative_to(ROOT.resolve()).as_posix())
    return sorted(set(found))


def flake_outputs(text):
    outputs = []
    host_pattern = r"(nixosConfigurations\.[A-Za-z0-9_-]+)\s*=\s*mkHost\s*\{(.*?)\n\s*\};"
    for match in re.finditer(host_pattern, text, re.S):
        body = match.group(2)
        software = re.search(r"software\s*=\s*\./([^\s;]+)", body)
        hardware = re.search(r"hardware\s*=\s*\./([^\s;]+)", body)
        specials = re.findall(r"specialArgs\.([A-Za-z0-9_-]+)\s*=", body)
        outputs.append(
            {
                "name": match.group(1),
                "software": software.group(1),
                "hardware": hardware.group(1),
                "specials": specials,
            }
        )
    home_pattern = (
        r"(homeConfigurations\.[A-Za-z0-9_-]+)\s*=\s*"
        r"home-manager\.lib\.homeManagerConfiguration\s*\{(.*?)\n\s*\};"
    )
    home = re.search(home_pattern, text, re.S)
    body = home.group(2)
    modules = re.findall(r"\./([A-Za-z0-9_./-]+\.nix)", body)
    extra = re.search(r"homeExtraSpecialArgs\s*=\s*\{(.*?)\};", text, re.S)
    extra_body = extra.group(1)
    names = []
    for inherit in re.findall(r"inherit\s+([^;]+);", extra_body):
        names.extend(inherit.split())
    names.extend(re.findall(r"(?m)^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", extra_body))
    outputs.append(
        {
            "name": home.group(1),
            "software": modules[0],
            "hardware": None,
            "specials": names,
        }
    )
    return outputs


def declared_sops():
    found = []
    for path in sorted(ROOT.rglob("*.nix")):
        if ".git" in path.parts or not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT).as_posix()
        keys = set(re.findall(r'sops\.secrets\."([^"\\]+)"', text))
        keys.update(re.findall(r"sops\.secrets\.'([^'\\]+)'", text))
        keys.update(re.findall(r'secretKey\s*=\s*"([^"\\]+)"', text))
        for key in keys:
            found.append((key, rel))
    return sorted(found)


def looks_like_path(token):
    if token.startswith("/") or "\\" in token or " " in token or "\n" in token:
        return True
    if "/" in token or token.startswith("."):
        return True
    if re.search(r"\.(nix|md|py|sh|yml|yaml|json|lock)$", token):
        return True
    return (ROOT / token).exists()


def path_exists(token):
    if token.startswith("/") or ".." in token.split("/"):
        return False
    candidate = (ROOT / token).resolve()
    try:
        candidate.relative_to(ROOT.resolve())
    except ValueError:
        return False
    return candidate.exists()


def tracked_files():
    result = subprocess.run(
        ["git", "ls-files"],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    files = []
    for line in result.stdout.splitlines():
        if line == "flake.lock" or line.startswith("secrets/"):
            continue
        files.append(line)
    return files


def unexpected_lines(lines, allowed):
    bad = []
    for line in lines:
        if line.strip() == "":
            continue
        if not allowed(line):
            bad.append(line)
    return bad


def check_sorted(rows, label, errors):
    ordered = sorted(rows, key=lambda row: tuple(row))
    if rows != ordered:
        errors.append("%s is not sorted" % label)


def check_invariants(lines, errors):
    bad = unexpected_lines(lines, lambda line: line.startswith("- "))
    for line in bad:
        errors.append("Invariants has unexpected line: %s" % line)
    bullets = [line for line in lines if line.startswith("- ")]
    if not 4 <= len(bullets) <= 6:
        errors.append("Invariants has %s bullets; expected 4 to 6" % len(bullets))
    if bullets != sorted(bullets):
        errors.append("Invariants bullets are not sorted")


def field_tokens(cell, errors, label):
    found = tokens_of(cell)
    if found is None:
        errors.append("%s must be backtick paths only: %s" % (label, cell))
        return []
    return found


def check_wiring(lines, errors):
    bad = unexpected_lines(
        lines,
        lambda line: line.startswith("|") or line.startswith("- "),
    )
    for line in bad:
        errors.append("Wiring has unexpected line: %s" % line)
    header, separators, data = table_parts(lines)
    if header != WIRING_HEADER:
        errors.append("Wiring header is %s" % header)
        return
    if separators != 1:
        errors.append("Wiring table separator count is %s" % separators)
    if any(len(row) != len(WIRING_HEADER) for row in data):
        errors.append("Wiring rows must have 5 columns")
        return
    flake = flake_outputs((ROOT / "flake.nix").read_text(encoding="utf-8"))
    groups = []
    for row in data:
        output_tokens = tokens_of(row[0])
        if output_tokens is None or len(output_tokens) != 1:
            errors.append("Wiring output cell is not one token: %s" % row[0])
            return
        name = output_tokens[0]
        if not groups or groups[-1][0] != name:
            groups.append((name, []))
        groups[-1][1].append(row)
    names = [name for name, _rows in groups]
    expected_names = [item["name"] for item in flake]
    if names != expected_names:
        errors.append("Wiring order %s != flake order %s" % (names, expected_names))
        return
    by_name = {item["name"]: item for item in flake}
    for name, rows in groups:
        spec = by_name[name]
        software = []
        hardware = []
        imports = []
        specials = []
        for row in rows:
            software_tokens = field_tokens(row[1], errors, "Wiring software")
            if row[1].strip() == "":
                pass
            elif software_tokens is None or len(software_tokens) != 1:
                errors.append("Wiring software cell is invalid: %s" % row[1])
            else:
                software.extend(software_tokens)
            hw = row[2].strip()
            if hw == "":
                pass
            elif hw == "none":
                hardware.append(None)
            else:
                hw_tokens = tokens_of(hw)
                if hw_tokens is None or len(hw_tokens) != 1:
                    errors.append("Wiring hardware cell is invalid: %s" % row[2])
                else:
                    hardware.extend(hw_tokens)
            import_tokens = field_tokens(row[3], errors, "Wiring imports")
            if not import_tokens:
                errors.append("Wiring imports cell is empty for %s" % name)
            else:
                imports.extend(import_tokens)
            special = row[4].strip()
            if special == "":
                pass
            elif special == "none":
                specials.append(set())
            elif re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*(?: [A-Za-z_][A-Za-z0-9_-]*)*", special):
                specials.append(set(special.split()))
            else:
                errors.append("Wiring specialArgs cell is invalid: %s" % row[4])
        if software != [spec["software"]]:
            errors.append("Wiring software for %s is %s" % (name, software))
        if spec["hardware"] is None:
            if hardware != [None]:
                errors.append("Wiring hardware for %s is %s" % (name, hardware))
        elif hardware != [spec["hardware"]]:
            errors.append("Wiring hardware for %s is %s" % (name, hardware))
        expected_imports = nix_imports(ROOT / spec["software"])
        if sorted(set(imports)) != expected_imports:
            errors.append("Wiring imports for %s are %s" % (name, sorted(set(imports))))
        wanted = set(spec["specials"])
        if not specials:
            errors.append("Wiring specialArgs missing for %s" % name)
        elif wanted == set():
            if specials != [set()]:
                errors.append("Wiring specialArgs for %s are %s" % (name, specials))
        else:
            merged = set()
            for item in specials:
                merged |= item
            if merged != wanted or any(item == set() for item in specials):
                errors.append("Wiring specialArgs for %s are %s" % (name, sorted(merged)))
    bullets = [line for line in lines if line.startswith("- ")]
    if bullets != sorted(bullets):
        errors.append("Wiring bullets are not sorted")
    seen = {parent: set() for parent in PARENTS}
    for bullet in bullets:
        mentioned = [parent for parent in PARENTS if "`%s`" % parent in bullet]
        if len(mentioned) != 1:
            errors.append("Wiring bullet must name one shared module: %s" % bullet)
            continue
        parent = mentioned[0]
        raw = re.findall(r"`([^`]*)`", bullet)
        if parent not in raw:
            errors.append("Wiring bullet lost %s" % parent)
            continue
        for path in raw:
            if path != parent:
                seen[parent].add(path)
    for parent in PARENTS:
        expected = nix_imports(ROOT / parent)
        if sorted(seen[parent]) != expected:
            errors.append("Wiring bullet imports for %s are %s" % (parent, sorted(seen[parent])))


def check_feature(lines, errors):
    bad = unexpected_lines(lines, lambda line: line.startswith("|"))
    for line in bad:
        errors.append("Feature index has unexpected line: %s" % line)
    header, separators, data = table_parts(lines)
    if header != FEATURE_HEADER:
        errors.append("Feature index header is %s" % header)
        return
    if separators != 1:
        errors.append("Feature index separator count is %s" % separators)
    if any(len(row) != 3 for row in data):
        errors.append("Feature index rows must have 3 columns")
        return
    check_sorted(data, "Feature index", errors)
    for row in data:
        files = tokens_of(row[1])
        anchor = tokens_of(row[2])
        if not files:
            errors.append("Feature index files cell is empty: %s" % row[0])
            continue
        if anchor is None or len(anchor) != 1 or anchor[0] == "":
            errors.append("Feature index anchor cell is invalid: %s" % row[0])
            continue
        symbol = anchor[0]
        for rel in files:
            file_path = ROOT / rel
            if not file_path.is_file():
                errors.append("Feature index file missing: %s" % rel)
                continue
            text = file_path.read_text(encoding="utf-8")
            if symbol not in text:
                errors.append("Anchor %s missing from %s" % (symbol, rel))


def check_where(lines, errors):
    bad = unexpected_lines(lines, lambda line: line.startswith("|"))
    for line in bad:
        errors.append("Where to change X has unexpected line: %s" % line)
    header, separators, data = table_parts(lines)
    if header != WHERE_HEADER:
        errors.append("Where to change X header is %s" % header)
        return
    if separators != 1:
        errors.append("Where to change X separator count is %s" % separators)
    if any(len(row) != 3 for row in data):
        errors.append("Where to change X rows must have 3 columns")
        return
    check_sorted(data, "Where to change X", errors)
    for row in data:
        for cell in row[1:]:
            found = tokens_of(cell)
            if not found:
                errors.append("Where to change X cell is empty: %s" % row[0])


def check_sops(lines, errors):
    bad = unexpected_lines(lines, lambda line: line.startswith("|"))
    for line in bad:
        errors.append("Sops key owners has unexpected line: %s" % line)
    header, separators, data = table_parts(lines)
    if header != SOPS_HEADER:
        errors.append("Sops key owners header is %s" % header)
        return
    if separators != 1:
        errors.append("Sops key owners separator count is %s" % separators)
    if any(len(row) != 2 for row in data):
        errors.append("Sops key owners rows must have 2 columns")
        return
    check_sorted(data, "Sops key owners", errors)
    owned = []
    for row in data:
        key_tokens = tokens_of(row[0])
        file_tokens = tokens_of(row[1])
        if key_tokens is None or len(key_tokens) != 1:
            errors.append("Sops key cell is invalid: %s" % row[0])
            continue
        if file_tokens is None or len(file_tokens) != 1:
            errors.append("Sops file cell is invalid: %s" % row[1])
            continue
        key = key_tokens[0]
        rel = file_tokens[0]
        owned.append((key, rel))
        file_path = ROOT / rel
        if not file_path.is_file():
            errors.append("Sops file missing: %s" % rel)
            continue
        if key not in file_path.read_text(encoding="utf-8"):
            errors.append("Sops key %s missing from %s" % (key, rel))
    declared = declared_sops()
    if owned != declared:
        missing = sorted(set(declared) - set(owned))
        extra = sorted(set(owned) - set(declared))
        if missing:
            errors.append("Sops keys missing from the map: %s" % missing)
        if extra:
            errors.append("Sops keys not declared in nix: %s" % extra)


def check_paths(text, sops_keys, errors):
    for match in re.finditer(r"`([^`]*)`", text):
        token = match.group(1)
        if token == "":
            errors.append("empty backtick")
            continue
        if any(char in token for char in "{}*?"):
            errors.append("brace or glob backtick: %s" % token)
            continue
        if token in sops_keys:
            continue
        if looks_like_path(token) and not path_exists(token):
            errors.append("missing path: %s" % token)


def check_coverage(text, errors):
    missing = []
    for rel in tracked_files():
        if "`%s`" % rel not in text:
            missing.append(rel)
    if missing:
        errors.append("unmapped files: %s" % missing)
    return len(tracked_files()) - len(missing)


def check_aliases(errors):
    text = (ROOT / "home/alias.nix").read_text(encoding="utf-8")
    help_match = re.search(r'^\s*help\s*=\s*"(.*)"\s*;\s*$', text, re.M)
    if help_match is None:
        errors.append("alias help string was not found")
        return
    help_names = re.findall(r"'  (\S+)", help_match.group(1))
    keys = []
    for line in text.splitlines():
        match = re.match(r'\s*(?:"([^"]+)"|([A-Za-z_][A-Za-z0-9_-]*))\s*=', line)
        if match:
            keys.append(match.group(1) or match.group(2))
    if set(keys) != set(help_names):
        errors.append(
            "alias help mismatch defined=%s help=%s" % (sorted(set(keys)), sorted(set(help_names)))
        )


def sops_key_set(lines):
    keys = set()
    for line in lines:
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 2 or cells[0] == "Key":
            continue
        if cells and all(re.fullmatch(r":?-{3,}:?", cell) for cell in cells):
            continue
        found = tokens_of(cells[0])
        if found and len(found) == 1:
            keys.add(found[0])
    return keys


def main():
    if not MAP_PATH.is_file():
        print("FEATURE_MAP.md is missing")
        return 1
    data = MAP_PATH.read_bytes()
    text = data.decode("utf-8")
    lines = text.splitlines()
    errors = []
    if len(lines) > 120:
        errors.append("line count %s exceeds 120" % len(lines))
    if len(data) / 4 > 2000:
        errors.append("estimated tokens %s exceed 2000" % (len(data) / 4))
    for number, line in enumerate(lines, 1):
        if len(line) > 200:
            errors.append("line %s length %s exceeds 200" % (number, len(line)))
    if "<!--" in text:
        errors.append("HTML comment found")
    if "http://" in text or "https://" in text:
        errors.append("URL found")
    if not lines or lines[0] != "# Feature map":
        errors.append("title must be '# Feature map'")
    names, chunks = split_sections(lines)
    if names != SECTIONS:
        errors.append("sections are %s" % names)
        chunks = [[] for _ in SECTIONS]
    else:
        check_invariants(chunks[0], errors)
        check_wiring(chunks[1], errors)
        check_feature(chunks[2], errors)
        check_where(chunks[3], errors)
        check_sops(chunks[4], errors)
        check_paths(text, sops_key_set(chunks[4]), errors)
    mapped = check_coverage(text, errors)
    check_aliases(errors)
    if errors:
        print("\n".join(errors))
        return 1
    max_line = max(len(line) for line in lines)
    print(
        "feature map ok lines=%s bytes=%s tokens=%s max_line=%s mapped=%s"
        % (len(lines), len(data), len(data) / 4, max_line, mapped)
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
