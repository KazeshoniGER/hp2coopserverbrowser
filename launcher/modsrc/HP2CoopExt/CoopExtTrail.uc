//================================================================================
// CoopExtTrail - the way a player has walked on this map, as points a short
// step apart (CoopExtGates: did they walk through a door that has shut?).
// A jump to another place (teleport) is no way: the trail goes back to where
// it passed that place before, or continues the other player's trail there.
//================================================================================

class CoopExtTrail extends Object;

const STEP = 64.0;
const JUMP = 300.0;       // further than this between two looks is a teleport
const HOP = 600.0;        // ... one this short to a new place is kept as walked
const SAME_PLACE = 100.0; // this near a point is that point
const BESIDE = 400.0;     // put beside the other player

var vector P[1024];
var int N;

function vector At(int i)
{
    return P[i];
}

function Clear()
{
    N = 0;
}

function Add(vector v)
{
    local int i;

    // full: the older half goes
    if (N >= ArrayCount(P))
    {
        N = ArrayCount(P) / 2;
        for (i = 0; i < N; i++)
            P[i] = P[i + N];
    }
    P[N++] = v;
}

// The player is at v now, the other one at o (bOther: known).
function Walk(vector v, CoopExtTrail other, vector o, bool bOther)
{
    local float d;
    local int i;

    if (N == 0)
    {
        Add(v);
        return;
    }
    d = VSize(v - P[N - 1]);
    if (d < STEP)
        return;
    if (d > JUMP)
    {
        for (i = N - 1; i >= 0; i--)
            if (VSize(P[i] - v) < SAME_PLACE)
            {
                N = i + 1;
                return;
            }
        if (bOther && VSize(v - o) < BESIDE && other.N > 0 && VSize(v - other.At(other.N - 1)) < HOP)
        {
            N = other.N;
            for (i = 0; i < N; i++)
                P[i] = other.At(i);
        }
        else if (d > HOP)
            N = 0;
    }
    Add(v);
}
