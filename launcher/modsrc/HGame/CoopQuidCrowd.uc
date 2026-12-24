//================================================================================
// CoopQuidCrowd - the crowd's shouts in a Quidditch match in co-op. Which line
// is spoken is chosen by chance: CoopSaid finds the last one here, CoopLine is
// the same one in the partner's game (see CoopExtQuidWatch). In here, since
// these lists are too large to be read from another class.
//================================================================================

class CoopQuidCrowd injects QuidditchCrowdDialogMgr;

// The place of the last line spoken in our lists.
function bool CoopSaid(out int a, out int h, out int v)
{
    local float t;

    a = 0;
    t = Dialog.fTimeLastSaid;
    if (t <= 0)
        return false;
    for (h = 0; h < 6; h++)
        if (Dialog.House[h].fTimeLastSaid == t)
            for (v = 0; v < 30; v++)
                if (Dialog.House[h].Variant[v].fTimeLastSaid == t)
                    return true;
    return false;
}

function Sound CoopLine(int a, int h, int v)
{
    return Dialog.House[Clamp(h, 0, 5)].Variant[Clamp(v, 0, 29)].dlgSound;
}
