# Gives every nonblocking assignment the same 1 ns delay: upstream mixes both kinds and the
# simulator then lets defaults overwrite the real values (synthesis ignores the delays).
import re, sys
src, dst, kind = sys.argv[1:4]
out = []
for l in open(src).read().split('\n'):
    if '#1' not in l and not l.strip().startswith('//'):
        if kind == 'ctrl' and re.match(r"^\s*(else\s+)?(begin\s+)?(if ?\(.*\)\s*)?(always @\(posedge sysclk\) )?[\w\[\]:. ]+<=\s*(?!#)[^=].*;", l) and 'assign' not in l:
            if not re.search(r"if ?\(.*<=.*\)", l): l = re.sub(r"(\w|\])(\s*)<=\s*(?!#)", r"\1\2<= #1 ", l, count=1)
        elif kind == 'cache' and (re.search(r"(\w|\])\s*<=\s*[^=]", l) and l.rstrip().endswith((';', '?')) or re.match(r"\s*always @\(posedge clk\) \w+ <= ", l)):
            l = re.sub(r"((?:^|\)|begin|else)\s*[\w\[\]:]+\s*)<=\s*(?!#)", r"\1<= #1 ", l, count=1)
    out.append(l)
open(dst, 'w').write('\n'.join(out))
