//================================================================================
// CoopQuidTaunts - the seekers' taunts in a Quidditch match in co-op. Which
// line is spoken is chosen by chance: CoopSaid finds the last one here,
// CoopLine is the same one in the partner's game (see CoopExtQuidWatch). In
// here, since these lists are too large to be read from another class.
//================================================================================

class CoopQuidTaunts injects QuidditchTauntMgr;

// The place of the last line spoken in our lists.
function bool CoopSaid(out int a, out int h, out int v)
{
    local float t;
    local int i;

    for (i = 1; i < 5; i++)
        if (Taunts[i].fTimeLastSaid > t)
        {
            t = Taunts[i].fTimeLastSaid;
            a = i;
        }
    if (t <= 0)
        return false;
    for (h = 0; h < 6; h++)
        if (Taunts[a].House[h].fTimeLastSaid == t)
            for (v = 0; v < 5; v++)
                if (Taunts[a].House[h].Variant[v].fTimeLastSaid == t)
                    return true;
    return false;
}

function Sound CoopLine(int a, int h, int v)
{
    return Taunts[Clamp(a, 1, 4)].House[Clamp(h, 0, 5)].Variant[Clamp(v, 0, 4)].dlgSound;
}
