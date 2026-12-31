"""Writes src/unicode_widths.zig from the Unicode data of the Python that runs it."""

import unicodedata as u
SPACED={0x600,0x601,0x602,0x603,0x604,0x605,0x6dd,0x70f,0x890,0x891,0x8e2,0x110bd,0x110cd,0xad}
WIDE=[(0x3400,0x4dbf),(0x4e00,0x9fff),(0xf900,0xfaff),(0x20000,0x2fffd),(0x30000,0x3fffd)]
def w(c):
    cat=u.category(chr(c))
    if cat=='Cs': return 1
    if 0x1160<=c<=0x11ff or 0xd7b0<=c<=0xd7ff: return 0
    if c in SPACED: return 1
    if cat in('Mn','Me','Cf'): return 0
    if any(a<=c<=b for a,b in WIDE): return 2
    if cat=='Cn': return None
    return 2 if u.east_asian_width(chr(c)) in 'WF' else 1
rs=[];cur=None
for c in range(0xa0,0x110000):
    x=w(c)
    if x is None: continue
    if x==1: cur=None; continue
    if cur is not None and rs[cur][2]==x and c-rs[cur][1]<=64: rs[cur][1]=c
    else: rs.append([c,c,x]); cur=len(rs)-1
def table(name,doc,x):
    out=[f'/// {doc}',f'pub const {name} = [_]Range{{']
    line='   '
    for a,b,_ in [r for r in rs if r[2]==x]:
        item=f' .{{ 0x{a:x}, 0x{b:x} }},'
        if len(line+item)>92: out.append(line); line='   '
        line+=item
    out+= [line,'};']
    return '\n'.join(out)
print(f'''//! The characters that do not take one cell of a terminal, from Unicode {u.unidata_version}.
//!
//! Two cells: `East_Asian_Width` is `W` or `F`. None: the general category is `Mn`, `Me` or `Cf`,
//! or it is a vowel or a final consonant of a Korean syllable in parts. The signs of `Cf` that are
//! seen (U+00AD, U+0600 and others that stand before numbers) take one. Unassigned characters
//! between two of a range belong to it.
//!
//! `python3 scripts/unicode_widths.py > src/unicode_widths.zig` writes this file, and `zig fmt`
//! gives it its form.

/// The first and the last character.
pub const Range = struct {{ u21, u21 }};

{table('wide','Take two cells.',2)}

{table('hidden','Take no cell.',0)}''')
