//================================================================================
// CoopExtLooks - what the game picks at random when a level begins looks the
// same in both games: the colours of the beans that lie about and the size of
// the gnomes. So is which of its snails the library lets out. Both games work
// it out from the names, nothing is sent.
// (What appears later brings its looks along: CoopExtGoodies, CoopExtFoes.)
//================================================================================

class CoopExtLooks extends Object;

const FRESH = 2.0;            // a level this young was not loaded from a save
const COLOURS = 17;

static function Settle(CoopManager m)
{
    local Jellybean b;
    local GNOME g;
    local Trigger t;
    local int n;

    if (m.Level.TimeSeconds > FRESH)
        return;
    foreach m.AllActors(class'Jellybean', b)
    {
        // (the others have one colour each)
        if (b.Class.Name != 'Jellybean' || b.bDeleteMe)
            continue;
        b.iSkinTexture = (Number(b) * 5 + Len(m.MapName())) % COLOURS;
        b.bInitialized = true;
        b.Skin = Colour(b.iSkinTexture);
    }
    foreach m.AllActors(class'GNOME', g)
    {
        n = Number(g) * 7 + Len(m.MapName());
        g.DrawScale = 1.0 + 0.05 * (n % 11);
        g.Fatness = 112 + 4 * ((n * 5) % 13);
    }
    foreach m.AllActors(class'Trigger', t)
        if (t.Class.Name == 'DD39RandomEventTrigger' && t.Tag == 'SnailRandTrig')
            SameSnails(m, t);
}

// One of three places, each with two snails: a sequence of a single step
// answers in place of the trigger that would throw the dice in each game.
static function SameSnails(CoopManager m, Trigger t)
{
    local RoundRobin r;

    r = m.Spawn(class'RoundRobin', , t.Tag);
    if (r == None)
        return;
    switch ((Len(m.MapName()) + Number(t)) % 3)
    {
        case 0: r.OutEvents[0] = 'orangesnailst'; break;
        case 1: r.OutEvents[0] = 'orangesnailst1'; break;
        case 2: r.OutEvents[0] = 'orangesnailst2'; break;
    }
    t.Tag = '';
}

// As Jellybean.PreBeginPlay has them. (Called a second time, while the level
// starts, that one hangs the game.)
static function Texture Colour(int i)
{
    switch (i)
    {
        case 0: return Texture'skBeanBlueSpotTex0';
        case 1: return Texture'skJellybeanTex0';
        case 2: return Texture'skBeanBlackTex0';
        case 3: return Texture'skBeanPurpleTex0';
        case 4: return Texture'skBeanRedTex0';
        case 5: return Texture'skBeanDarkGreenTex0';
        case 6: return Texture'skBeanBogieTex0';
        case 7: return Texture'skBlueJellyBeanTex0';
        case 8: return Texture'skGreenJellyBeanTex0';
        case 9: return Texture'skGreenPurpleCheckerBeanTex0';
        case 10: return Texture'skSpottedJellyBeanTex0';
        case 11: return Texture'skRedBlackStripeBeanTex0';
        case 12: return Texture'skBeanBrownTex0';
        case 13: return Texture'skBeanDkBlueTex0';
        case 14: return Texture'skBeanMauveTex0';
        case 15: return Texture'skBeanOrngeTex0';
        case 16: return Texture'skBeanYellowyTex0';
    }
    return None;
}

// The number at the end of its name.
static function int Number(Actor a)
{
    local string s;
    local int i;

    s = string(a.Name);
    i = Len(s);
    while (i > 0 && Mid(s, i - 1, 1) >= "0" && Mid(s, i - 1, 1) <= "9")
        i--;
    return int(Mid(s, i)) % 10000;
}
