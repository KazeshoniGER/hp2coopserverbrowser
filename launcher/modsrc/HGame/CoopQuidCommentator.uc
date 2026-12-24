//================================================================================
// CoopQuidCommentator - the commentator of a Quidditch match in co-op. Which
// line is spoken is chosen by chance: CoopSaid finds the last one here,
// CoopLine is the same one in the partner's game (see CoopExtQuidWatch). In
// here, since these lists are too large to be read from another class.
//================================================================================

class CoopQuidCommentator injects QuidditchCommentator;

// The place of the last line spoken in our lists.
function bool CoopSaid(out int a, out int h, out int v)
{
    local float t;
    local int i;

    for (i = 1; i < 43; i++)
        if (Comments[i].fTimeLastSaid > t)
        {
            t = Comments[i].fTimeLastSaid;
            a = i;
        }
    if (t <= 0)
        return false;
    for (h = 0; h < 6; h++)
        if (Comments[a].House[h].fTimeLastSaid == t)
            for (v = 0; v < 30; v++)
                if (Comments[a].House[h].Variant[v].fTimeLastSaid == t)
                    return true;
    return false;
}

function Sound CoopLine(int a, int h, int v)
{
    return Comments[Clamp(a, 1, 42)].House[Clamp(h, 0, 5)].Variant[Clamp(v, 0, 29)].dlgSound;
}
