#!/usr/bin/env python3
import io
import sys
import tokenize
from pathlib import Path


def eol(text, index):
    size = len(text)
    while index < size and text[index] not in "\r\n":
        index += 1
    return index


def position(text, index):
    line = text.count("\n", 0, index) + 1
    last = text.rfind("\n", 0, index)
    column = index - last
    return line, column


def normalize_spans(spans):
    ordered = []
    for start, end in sorted(spans):
        if start == end:
            continue
        if end < start:
            raise ValueError("reversed span")
        if ordered and start < ordered[-1][1]:
            raise ValueError("overlapping spans")
        ordered.append((start, end))
    return ordered


def strip_comments(text, spans):
    spans = normalize_spans(spans)
    if not spans:
        return text
    drop = bytearray(len(text))
    for start, end in spans:
        for index in range(start, end):
            drop[index] = 1
    lines = text.splitlines(keepends=True)
    output = []
    emitted_code = False
    removed_before_code = False
    cursor = 0
    for line in lines:
        line_end = cursor + len(line)
        newline = ""
        body_end = len(line)
        if line.endswith("\r\n"):
            newline = "\r\n"
            body_end = len(line) - 2
        elif line.endswith("\n"):
            newline = "\n"
            body_end = len(line) - 1
        elif line.endswith("\r"):
            newline = "\r"
            body_end = len(line) - 1
        kept = []
        removed = False
        skipping = False
        for offset in range(body_end):
            if drop[cursor + offset]:
                removed = True
                skipping = True
                continue
            char = line[offset]
            if skipping and char == " " and kept and kept[-1] == " ":
                continue
            skipping = False
            kept.append(char)
        kept_text = "".join(kept)
        cursor = line_end
        if removed and kept_text.strip() == "":
            if not emitted_code:
                removed_before_code = True
            continue
        if kept_text.strip() == "" and not emitted_code and removed_before_code:
            continue
        if removed:
            kept_text = kept_text.rstrip(" \t")
        if kept_text.strip() != "":
            emitted_code = True
        output.append(kept_text + newline)
    return "".join(output)


def nix_comment_spans(text):
    spans = []

    def scan_string(index):
        size = len(text)
        index += 1
        while index < size:
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            if text.startswith("${", index):
                index = scan_expr(index + 2, True)
                if index < size and text[index] == "}":
                    index += 1
                continue
            if text[index] == '"':
                return index + 1
            index += 1
        return index

    def scan_indented(index):
        size = len(text)
        index += 2
        while index < size:
            if text.startswith("'''", index):
                index += 3
                continue
            if text.startswith("''$", index):
                index += 3
                continue
            if text.startswith("''\\", index):
                index += 4 if index + 3 < size else size - index
                continue
            if text.startswith("''", index):
                return index + 2
            if text.startswith("${", index):
                index = scan_expr(index + 2, True)
                if index < size and text[index] == "}":
                    index += 1
                continue
            index += 1
        return index

    def scan_expr(index, in_interp):
        size = len(text)
        depth = 0
        while index < size:
            char = text[index]
            if char == "#":
                end = eol(text, index + 1)
                spans.append((index, end))
                index = end
                continue
            if char == "/" and index + 1 < size and text[index + 1] == "*":
                end = index + 2
                while end + 1 < size and not (text[end] == "*" and text[end + 1] == "/"):
                    end += 1
                if end + 1 < size:
                    spans.append((index, end + 2))
                    index = end + 2
                else:
                    spans.append((index, size))
                    return size
                continue
            if char == '"':
                index = scan_string(index)
                continue
            if char == "'" and index + 1 < size and text[index + 1] == "'":
                index = scan_indented(index)
                continue
            if text.startswith("${", index):
                index = scan_expr(index + 2, True)
                if index < size and text[index] == "}":
                    index += 1
                continue
            if char == "{":
                if in_interp:
                    depth += 1
                index += 1
                continue
            if char == "}":
                if in_interp and depth == 0:
                    return index
                if in_interp:
                    depth -= 1
                index += 1
                continue
            index += 1
        return index

    scan_expr(0, False)
    return normalize_spans(spans)


def shell_comment_spans(text):
    spans = []
    size = len(text)

    def skip_single(index):
        index += 1
        while index < size and text[index] != "'":
            index += 1
        return index + 1 if index < size else size

    def scan_ansi(index):
        while index < size:
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            if text[index] == "'":
                return index + 1
            index += 1
        return index

    def scan_double(index):
        while index < size:
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            if text.startswith("$((", index):
                index = scan_arith(index + 3)
                continue
            if text.startswith("$(", index):
                index = scan_words(index + 2, ")")
                continue
            if text.startswith("${", index):
                index = scan_param(index + 2)
                continue
            if text[index] == "`":
                index = scan_words(index + 1, "`")
                continue
            if text[index] == '"':
                return index + 1
            index += 1
        return index

    def scan_arith(index):
        while index < size:
            if text.startswith("$((", index):
                index = scan_arith(index + 3)
                continue
            if text.startswith("$(", index):
                index = scan_words(index + 2, ")")
                continue
            if text.startswith("${", index):
                index = scan_param(index + 2)
                continue
            if text.startswith("))", index):
                return index + 2
            if text[index] == "'":
                index = skip_single(index)
                continue
            if text[index] == '"':
                index = scan_double(index + 1)
                continue
            if text[index] == "`":
                index = scan_words(index + 1, "`")
                continue
            index += 1
        return index

    def scan_param(index):
        while index < size:
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            if text[index] == "'":
                index = skip_single(index)
                continue
            if text[index] == '"':
                index = scan_double(index + 1)
                continue
            if text.startswith("$((", index):
                index = scan_arith(index + 3)
                continue
            if text.startswith("$(", index):
                index = scan_words(index + 2, ")")
                continue
            if text.startswith("${", index):
                index = scan_param(index + 2)
                continue
            if text[index] == "`":
                index = scan_words(index + 1, "`")
                continue
            if text[index] == "}":
                return index + 1
            index += 1
        return index

    def read_delim(index):
        quoted = False
        chars = []
        while index < size:
            char = text[index]
            if char in " \t\r\n;|&<>()":
                break
            if char == "#" and not chars and not quoted:
                break
            if char == "\\":
                if index + 1 < size and text[index + 1] == "\n":
                    index += 2
                    continue
                if index + 1 < size:
                    quoted = True
                    chars.append(text[index + 1])
                    index += 2
                    continue
            if char == "'":
                quoted = True
                index += 1
                while index < size and text[index] != "'":
                    chars.append(text[index])
                    index += 1
                if index < size:
                    index += 1
                continue
            if char == '"':
                quoted = True
                index += 1
                while index < size and text[index] != '"':
                    if text[index] == "\\" and index + 1 < size:
                        chars.append(text[index + 1])
                        index += 2
                        continue
                    chars.append(text[index])
                    index += 1
                if index < size:
                    index += 1
                continue
            chars.append(char)
            index += 1
        return "".join(chars), index, quoted

    def consume_quoted_heredoc(index, delim, strip_tabs):
        while index < size:
            content_end = text.find("\n", index)
            if content_end < 0:
                content_end = size
            start = index
            if strip_tabs:
                while start < content_end and text[start] == "\t":
                    start += 1
            if text[start:content_end] == delim:
                return content_end + 1 if content_end < size else size
            index = content_end + 1 if content_end < size else size
        return index

    def consume_unquoted_heredoc(index, delim, strip_tabs):
        while index < size:
            at_bol = index == 0 or text[index - 1] == "\n"
            if at_bol:
                content_end = text.find("\n", index)
                if content_end < 0:
                    content_end = size
                start = index
                if strip_tabs:
                    while start < content_end and text[start] == "\t":
                        start += 1
                if text[start:content_end] == delim:
                    return content_end + 1 if content_end < size else size
            if text.startswith("$((", index):
                index = scan_arith(index + 3)
                continue
            if text.startswith("$(", index):
                index = scan_words(index + 2, ")")
                continue
            if text.startswith("${", index):
                index = scan_param(index + 2)
                continue
            if text[index] == "`":
                index = scan_words(index + 1, "`")
                continue
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            index += 1
        return index

    def scan_words(index, end):
        word_start = True
        depth = 0
        heredocs = []
        while index < size:
            char = text[index]
            if end == "`" and char == "`":
                return index + 1
            if char == "\\" and index + 1 < size and text[index + 1] == "\n":
                index += 2
                continue
            if char == "\\":
                word_start = False
                index += 2 if index + 1 < size else 1
                continue
            if char == "\n":
                index += 1
                word_start = True
                pending = heredocs
                heredocs = []
                for delim, quoted, strip_tabs in pending:
                    if quoted:
                        index = consume_quoted_heredoc(index, delim, strip_tabs)
                    else:
                        index = consume_unquoted_heredoc(index, delim, strip_tabs)
                continue
            if char in " \t\r":
                word_start = True
                index += 1
                continue
            if word_start and char == "#":
                comment_end = eol(text, index + 1)
                spans.append((index, comment_end))
                index = comment_end
                continue
            if char == "'":
                index = skip_single(index)
                word_start = False
                continue
            if char == '"':
                index = scan_double(index + 1)
                word_start = False
                continue
            if text.startswith("$((", index):
                index = scan_arith(index + 3)
                word_start = False
                continue
            if text.startswith("$(", index):
                index = scan_words(index + 2, ")")
                word_start = False
                continue
            if text.startswith("${", index):
                index = scan_param(index + 2)
                word_start = False
                continue
            if char == "$" and index + 1 < size and text[index + 1] == "'":
                index = scan_ansi(index + 2)
                word_start = False
                continue
            if char == "$" and index + 1 < size and text[index + 1] == '"':
                index = scan_double(index + 2)
                word_start = False
                continue
            if char == "$":
                word_start = False
                index += 1
                continue
            if char == "`":
                index = scan_words(index + 1, "`")
                word_start = False
                continue
            if text.startswith("<<<", index):
                index += 3
                word_start = True
                continue
            if text.startswith("<<", index):
                cursor = index + 2
                strip_tabs = False
                if cursor < size and text[cursor] == "-":
                    strip_tabs = True
                    cursor += 1
                while cursor < size and text[cursor] in " \t":
                    cursor += 1
                delim, cursor, quoted = read_delim(cursor)
                if delim:
                    heredocs.append((delim, quoted, strip_tabs))
                    index = cursor
                else:
                    index += 2
                word_start = True
                continue
            if text.startswith("<(", index) or text.startswith(">(", index):
                index = scan_words(index + 2, ")")
                word_start = False
                continue
            if text.startswith(("&&", "||", ";;", "|&", ">>", "<&", ">&", "<>"), index):
                index += 2
                word_start = True
                continue
            if char == "(":
                if end == ")":
                    depth += 1
                index += 1
                word_start = True
                continue
            if char == ")":
                if end == ")" and depth == 0:
                    return index + 1
                if end == ")" and depth > 0:
                    depth -= 1
                index += 1
                word_start = True
                continue
            if char in "|&;<>":
                index += 1
                word_start = True
                continue
            word_start = False
            index += 1
        return index

    start = 0
    if text.startswith("#!"):
        newline = text.find("\n")
        if newline < 0:
            return []
        start = newline + 1
    scan_words(start, None)
    return normalize_spans(spans)


def yaml_comment_spans(text):
    spans = []
    size = len(text)
    index = 0
    quote = None

    def line_indent(at):
        line_start = text.rfind("\n", 0, at) + 1
        indent = 0
        while line_start + indent < size and text[line_start + indent] == " ":
            indent += 1
        return indent

    def is_block_header(at):
        if at > 0 and text[at - 1] not in " \t\n\r":
            return False
        cursor = at + 1
        if cursor < size and text[cursor] in "+-":
            cursor += 1
        if cursor < size and text[cursor] in "123456789":
            cursor += 1
        while cursor < size and text[cursor] in " \t":
            cursor += 1
        if cursor < size and text[cursor] == "#":
            cursor = eol(text, cursor)
        return cursor >= size or text[cursor] in "\r\n"

    def consume_block(at):
        parent = line_indent(at)
        cursor = at + 1
        if cursor < size and text[cursor] in "+-":
            cursor += 1
        if cursor < size and text[cursor] in "123456789":
            cursor += 1
        while cursor < size and text[cursor] in " \t":
            cursor += 1
        if cursor < size and text[cursor] == "#":
            comment_end = eol(text, cursor)
            spans.append((cursor, comment_end))
            cursor = comment_end
        if cursor < size and text[cursor] == "\r":
            cursor += 1
        if cursor < size and text[cursor] == "\n":
            cursor += 1
        while cursor < size:
            content_end = text.find("\n", cursor)
            if content_end < 0:
                content_end = size
            body_end = content_end
            if body_end > cursor and text[body_end - 1] == "\r":
                body_end -= 1
            if text[cursor:body_end].strip() == "":
                cursor = content_end + 1 if content_end < size else size
                continue
            indent = 0
            while cursor + indent < body_end and text[cursor + indent] == " ":
                indent += 1
            if indent > parent:
                cursor = content_end + 1 if content_end < size else size
                continue
            return cursor
        return cursor

    while index < size:
        if quote == "'":
            if text[index] == "'" and index + 1 < size and text[index + 1] == "'":
                index += 2
                continue
            if text[index] == "'":
                quote = None
            index += 1
            continue
        if quote == '"':
            if text[index] == "\\":
                index += 2 if index + 1 < size else 1
                continue
            if text[index] == '"':
                quote = None
            index += 1
            continue
        if text[index] in "|>" and is_block_header(index):
            index = consume_block(index)
            continue
        if text[index] == "#" and (index == 0 or text[index - 1] in " \t\r\n"):
            comment_end = eol(text, index + 1)
            spans.append((index, comment_end))
            index = comment_end
            continue
        if text[index] == "'":
            quote = "'"
            index += 1
            continue
        if text[index] == '"':
            quote = '"'
            index += 1
            continue
        index += 1
    return normalize_spans(spans)


def python_comment_spans(text):
    spans = []
    try:
        tokens = tokenize.generate_tokens(io.StringIO(text).readline)
        for token in tokens:
            if token.type != tokenize.COMMENT:
                continue
            if (
                token.start[0] == 1
                and token.start[1] == 0
                and token.string.startswith("#!")
            ):
                continue
            start = line_column_offset(text, token.start)
            end = line_column_offset(text, token.end)
            spans.append((start, end))
    except tokenize.TokenError as exc:
        raise ValueError("python tokenizer failed: %s" % (exc,)) from exc
    return normalize_spans(spans)


def line_column_offset(text, point):
    line, column = point
    index = 0
    current = 1
    while current < line and index < len(text):
        newline = text.find("\n", index)
        if newline < 0:
            return len(text)
        index = newline + 1
        current += 1
    return index + column


def snippets(text, spans):
    return [text[start:end] for start, end in spans]


def self_test():
    nix_hash = '{ x = "a#b"; # c\n y = "https://example.com/a#frag"; z = "#ff00aa"; }\n'
    assert snippets(nix_hash, nix_comment_spans(nix_hash)) == ["# c"]
    nix_string = "{ x = \"a#b\"; # c\n y = ''\n  # keep\n  n=''${0##*/}\n''; }\n"
    nix_string_spans = nix_comment_spans(nix_string)
    assert snippets(nix_string, nix_string_spans) == ["# c"]
    stripped = strip_comments(nix_string, nix_string_spans)
    assert "# c" not in stripped
    assert "# keep" in stripped
    assert "''${0##*/}" in stripped
    assert "a#b" in stripped
    block = "/* block\n   /* still */\n1\n"
    assert snippets(block, nix_comment_spans(block)) == ["/* block\n   /* still */"]
    interp = '"${ # inner\n 1 }"'
    assert snippets(interp, nix_comment_spans(interp)) == ["# inner"]
    assert nix_comment_spans('"/* not */" # c\n')[0][0] == len('"/* not */" ')
    header = "# c\n\n{ x = 1; # t\n}\n"
    assert strip_comments(header, nix_comment_spans(header)) == "{ x = 1;\n}\n"
    assert strip_comments("{\n\n  x = 1;\n}\n", []) == "{\n\n  x = 1;\n}\n"
    shell = '#!/usr/bin/env bash\n# real\necho "${A}#${B}"\necho ${#n}\n'
    assert snippets(shell, shell_comment_spans(shell)) == ["# real"]
    assert shell_comment_spans("echo foo\\\n# glued\n") == []
    assert snippets("echo foo \\\n# c\n", shell_comment_spans("echo foo \\\n# c\n")) == ["# c"]
    assert shell_comment_spans("cat <<EOF\n# body\nEOF\n") == []
    assert shell_comment_spans("cat <<'EOF'\n# body\nEOF\n") == []
    assert snippets("cat <<EOF # trail\nbody\nEOF\n", shell_comment_spans("cat <<EOF # trail\nbody\nEOF\n")) == ["# trail"]
    assert snippets("echo $(echo A # c\necho B)\n", shell_comment_spans("echo $(echo A # c\necho B)\n")) == ["# c"]
    assert shell_comment_spans("echo ${foo:-a # b}\n") == []
    assert shell_comment_spans("echo $((16#ff))\n") == []
    assert shell_comment_spans("x=#foo\n") == []
    assert shell_comment_spans("echo 'foo'#bar\n") == []
    nested = "echo $( (echo A # c\necho B); echo C)\n"
    assert snippets(nested, shell_comment_spans(nested)) == ["# c"]
    hook = "mapfile -d '' staged < <(git diff --cached --name-only --diff-filter=ACMR -z -- '*.nix')\nif [ \"${#staged[@]}\" -gt 0 ]; then\nfi\n"
    assert shell_comment_spans(hook) == []
    assert snippets("key: 1 # c\n", yaml_comment_spans("key: 1 # c\n")) == ["# c"]
    assert yaml_comment_spans('key: "a # b"\n') == []
    assert yaml_comment_spans("key: 'a # b'\n") == []
    assert yaml_comment_spans("key: foo#bar\n") == []
    assert yaml_comment_spans("key: https://example.com/a#frag\n") == []
    assert yaml_comment_spans("key: |\n  echo # not yaml\n  echo \"#ff00aa\"\n") == []
    assert snippets("key: | # comment\n  value\n", yaml_comment_spans("key: | # comment\n  value\n")) == ["# comment"]
    assert yaml_comment_spans('key: "#ff00aa" # real\n')[0] == (15, 21)
    assert yaml_comment_spans("a: |\n  hello\nb: 1 # c\n") != []
    assert snippets("a: |\n  hello\nb: 1 # c\n", yaml_comment_spans("a: |\n  hello\nb: 1 # c\n")) == ["# c"]
    assert yaml_comment_spans("a: |\n\n  # maybe\n  x\n") == []
    assert yaml_comment_spans('key: "line\n  # not\n  end"\n') == []
    py = '#!/usr/bin/env python3\n# real\nx = "a # b"\ny = f"{ # inner\n1}"\nz = f"{1:#x}"\n'
    assert snippets(py, python_comment_spans(py)) == ["# real", "# inner"]
    assert strip_comments(py, python_comment_spans(py)).startswith("#!/usr/bin/env python3\n")
    twice = strip_comments(nix_hash, nix_comment_spans(nix_hash))
    assert strip_comments(twice, nix_comment_spans(twice)) == twice


def language_of(path):
    suffix = path.suffix.lower()
    if suffix == ".nix":
        return "nix"
    if suffix in {".sh", ".bash"}:
        return "shell"
    if suffix == ".py":
        return "python"
    if suffix in {".yml", ".yaml"}:
        return "yaml"
    try:
        with path.open("r", encoding="utf-8", newline="") as handle:
            first = handle.readline()
    except (OSError, UnicodeError):
        return None
    if not first.startswith("#!"):
        return None
    lowered = first.lower()
    if "python" in lowered:
        return "python"
    if "bash" in lowered or "dash" in lowered or lowered.endswith("sh\n") or "/sh" in lowered:
        return "shell"
    return None


def iter_code_files(root):
    for path in sorted(root.rglob("*")):
        if not path.is_file() or path.is_symlink():
            continue
        if any(part in {".git", "secrets", ".direnv"} or part == "result" or part.startswith("result-") for part in path.parts):
            continue
        if path.name == "flake.lock":
            continue
        language = language_of(path)
        if language is not None:
            yield path, language


def spans_for(language, text):
    if language == "nix":
        return nix_comment_spans(text)
    if language == "shell":
        return shell_comment_spans(text)
    if language == "yaml":
        return yaml_comment_spans(text)
    if language == "python":
        return python_comment_spans(text)
    raise ValueError(language)


def main(argv):
    self_test()
    if "--self-test" in argv:
        print("self-test ok")
        return 0
    root = Path(__file__).resolve().parents[1]
    if "--root" in argv:
        root = Path(argv[argv.index("--root") + 1]).resolve()
    fix = "--fix" in argv
    findings = []
    checked = 0
    for path, language in iter_code_files(root):
        with path.open("r", encoding="utf-8", newline="") as handle:
            text = handle.read()
        spans = spans_for(language, text)
        checked += 1
        if not spans:
            continue
        rel = path.relative_to(root)
        if fix:
            with path.open("w", encoding="utf-8", newline="") as handle:
                handle.write(strip_comments(text, spans))
        for start, end in spans:
            line, column = position(text, start)
            snippet = text[start:end].replace("\n", "\\n")
            if len(snippet) > 80:
                snippet = snippet[:77] + "..."
            findings.append("%s:%s:%s: %s" % (rel, line, column, snippet))
    if findings and not fix:
        print("\n".join(findings))
        print("found %s comment(s) in %s file(s)" % (len(findings), len({item.split(':', 1)[0] for item in findings})))
        return 1
    if fix and findings:
        print("removed comments from %s file(s)" % (len({item.split(':', 1)[0] for item in findings}),))
    print("checked %s code files, no comments" % (checked,))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
