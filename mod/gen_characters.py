"""Generates CoopCharacterList.uc from launcher/characters.json.

Usage: python -I gen_characters.py <characters.json> <output .uc>

The mod only accepts characters from this generated list, so a peer can never
make the game load anything else.
"""
import json
import re
import sys

ID_RE = re.compile(r'^[a-z0-9]{1,24}$')
NAME_RE = re.compile(r'^sk[A-Za-z0-9_]{1,60}$')


def main():
    src, out = sys.argv[1], sys.argv[2]
    with open(src, encoding='utf-8') as f:
        chars = json.load(f)['characters']

    find_cases, look_cases = [], []
    seen = set()
    for c in chars:
        cid, mesh = c['id'], c['mesh']
        height = float(c.get('height', 42))
        scale = float(c.get('scale', 1.0))
        looks = c.get('looks', [])
        package = c.get('package', 'HPModels')
        if not re.match(r'^[A-Za-z0-9_]{1,40}$', package):
            raise SystemExit('bad package for %s' % cid)
        if not ID_RE.match(cid) or cid in seen:
            raise SystemExit('bad or duplicate id: %r' % cid)
        if not NAME_RE.match(mesh) or not mesh.endswith('Mesh'):
            raise SystemExit('bad mesh name: %r' % mesh)
        if len(looks) > 10 or any(not NAME_RE.match(l) for l in looks):
            raise SystemExit('bad looks for %s' % cid)
        if not (5 <= height <= 120) or not (0.2 <= scale <= 3):
            raise SystemExit('bad height/scale for %s' % cid)
        seen.add(cid)
        up = cid.upper()
        find_cases.append(
            '        case "%s": meshName = "%s.%s"; height = %.1f; scale = %.2f; numLooks = %d; return true;'
            % (up, package, mesh, height, scale, len(looks)))
        for i, l in enumerate(looks):
            look_cases.append('        case "%s_%d": return "HPModels.Skins.%s";' % (up, i, l))

    uc = '''//================================================================================
// CoopCharacterList - GENERATED from launcher/characters.json by
// mod/gen_characters.py. Do not edit by hand.
//================================================================================

class CoopCharacterList extends Object;

static function bool Find(string id, out string meshName, out float height, out float scale, out int numLooks)
{
    switch (Caps(id))
    {
%s
    }
    return false;
}

// Texture name (without Tex0/Tex1) of look n of character id, or "".
static function string LookTex(string id, int n)
{
    switch (Caps(id) $ "_" $ n)
    {
%s
    }
    return "";
}
''' % ('\n'.join(find_cases), '\n'.join(look_cases))
    with open(out, 'w', encoding='latin-1', newline='\n') as f:
        f.write(uc)
    print('generated %d characters' % len(chars))


if __name__ == '__main__':
    main()
