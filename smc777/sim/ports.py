# The Verilog of ghdl has "do" and "reg" as names and the ports in lower case
import re, sys
s = open(sys.argv[1]).read().replace("\\reg ", "reg_")
s = re.sub(r"\bdo\b", "do_", s)
i = re.search(r"^module T80s\b", s, re.M | re.I).start()
m = s[i:]
end = m.index(");")
names = re.findall(r"\b(\w+)\s*[,\n]", m[:end + 1])
names = [n for n in names if n.lower() not in ("input", "output", "wire")]
real = {"clk": "CLK", "cen": "CEN", "out0": "OUT0", "a": "A", "di": "DI", "do_": "DO"}
head = m[:end]
body = m[end:]
wires = []
for n in dict.fromkeys(names):
    up = real.get(n.lower(), n.upper()[:-2] + "_n" if n.lower().endswith("_n") else n)
    if up != n:
        head = re.sub(r"\b%s\b" % re.escape(n), up, head)
        body = re.sub(r"(?<![.\w])%s\b" % re.escape(n), up, body)
text = s[:i]  + re.sub("^module t80s", "module T80s_core", head, flags=re.I) + body
# a signal can be declared two times in a module
seen = set()
for line in text.split("\n"):
    if line.startswith("module"):
        seen.clear()
    d = re.match(r"\s*(?:wire|reg)\s+(?:\[[^]]*\]\s*)?(\w+)\s*;", line)
    if d and d.group(1) in seen:
        continue
    if d:
        seen.add(d.group(1))
    print(line)
