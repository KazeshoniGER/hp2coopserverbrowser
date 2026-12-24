//================================================================================
// CoopQuidPlayers - the players' shouts in a Quidditch match in co-op. Which
// line is spoken is chosen by chance: CoopSaid finds the last one here,
// CoopLine is the same one in the partner's game (see CoopExtQuidWatch). In
// here, since these lists are too large to be read from another class.
//================================================================================

class CoopQuidPlayers injects QuidditchPlayerDialogMgr;

// The place of the last line spoken in our lists.
function bool CoopSaid(out int a, out int h, out int v)
{
    local float t;
    local int i;

    for (i = 0; i < 2; i++)
        if (Dialog[i].fTimeLastSaid > t)
        {
            t = Dialog[i].fTimeLastSaid;
            a = i;
        }
    if (t <= 0)
        return false;
    for (h = 0; h < 6; h++)
        if (Dialog[a].House[h].fTimeLastSaid == t)
            for (v = 0; v < 30; v++)
                if (Dialog[a].House[h].Variant[v].fTimeLastSaid == t)
                    return true;
    return false;
}

function Sound CoopLine(int a, int h, int v)
{
    return Dialog[Clamp(a, 0, 1)].House[Clamp(h, 0, 5)].Variant[Clamp(v, 0, 29)].dlgSound;
}
