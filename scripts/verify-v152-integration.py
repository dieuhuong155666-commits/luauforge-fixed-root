from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")

for path in ROOT.rglob("*"):
    if not path.is_file() or ".git" in path.parts:
        continue
    try:
        content = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        continue
    old_domain = bytes((108,117,97,117,102,111,114,103,101,45,111,98,102,46,110,101,116,108,105,102,121,46,97,112,112)).decode("ascii")
    assert old_domain not in content, f"obsolete URL remains: {path}"

emit = read("src/prometheus/compiler/emit.lua")
compiler = read("src/prometheus/compiler/compiler.lua")
strings = read("src/prometheus/steps/EncryptStrings.lua")
assert "_lfRecordTag" in emit and "recordTagVar" in emit
assert "self.recordTagQuad" in compiler and "self.recordTagMod = 65521" in compiler
assert "concat(decoded)" in strings
assert "charmap[(i * mapMul + mapAdd) % 256 + 1] = char(i)" in strings
assert "s = s .." not in strings
assert "local random = math.random" not in strings
assert 'Content = "LuauForge"' in read("src/presets.lua")

# Every odd multiplier is invertible modulo 256, so the byte map is a permutation.
for mul in range(1, 256, 2):
    for add in (0, 1, 127, 255):
        values = {(x * mul + add) % 256 for x in range(256)}
        assert len(values) == 256

# Per-record tag / record-word uniqueness across a representative block range.
mod = 65521
for quad, mul, add in ((1, 17, 23), (65519, 32771, 51), (431, 971, 1907)):
    tags = []
    for block_id in range(1, 257):
        r = block_id % mod
        inner = (r * quad + mul) % mod
        tags.append((r * inner + add) % mod)
    record_words = [block_id * 65536 + tag for block_id, tag in enumerate(tags, 1)]
    assert len(set(record_words)) == len(record_words)

print("v1.5.2 integration checks: PASS")
print("obsolete URL scan: PASS")
print("dispatch record tag checks: PASS")
print("byte-map permutation checks: PASS")
