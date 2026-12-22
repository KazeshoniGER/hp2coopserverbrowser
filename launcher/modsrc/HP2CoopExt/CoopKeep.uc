//================================================================================
// CoopKeep - remembers actors for the extension.
//
// The parts of HP2CoopExt are plain objects. When a destroyed actor is freed
// (at every save), the engine clears references to it only inside actors: a
// plain object would keep pointing at freed memory and crash the game at the
// next look. So every actor remembered longer than one frame is kept here.
// A reference may become None at any time.
//================================================================================

class CoopKeep extends Info;

// CoopExtCutscene
var CutScene CutSeen[64];
var CutScene DeferredCut;     // our held cutscene, plays after the partner's
var CutScene PendingCut;      // held here, we wait (frozen)
var CutScene BarrierCut;
var CutScene AloneCut;        // playing without the partner: skipping needs no vote
var CutScene SoftSeen[64];    // SoftCut's answers so far

// CoopExtFoes
var HChar Foes[128];

// CoopExtGoodies
var HProp Placed[1000];       // here when the map started, or kept for this game alone
var int NumPlaced, PlacedHint; // entries used; where the search starts
var HProp Item[256];          // thrown out with the partner here: the same in both games

// CoopExtShots
var Actor Seen[256];          // shots already sent or not ours
var Actor Mirror[32];         // shots from the partner

// CoopExtMatch
var Duellist DuelOp;     // the opponent, kept from the start
var ParticleFX HChargeFX;      // the glow on the partner's wand
var CoopExtWatchCam WatchCam;
var baseWand WatchWand;        // an unseen wand at the partner's figure: its spells' size and position

// CoopExtQuidWatch
var Pawn AI[32];

// CoopExtWorld
var Mover Movers[512];
var Triggers Trigs[256];

// CoopExtGates
var Trigger Held[32];         // triggers of doors that wait for both players

// CoopExtCheck
var Actor Obj[1200];

// (another class can only read lists of less than 4096 bytes)
function Actor ObjAt(int i)
{
    return Obj[i];
}

function SetObj(int i, Actor a)
{
    Obj[i] = a;
}

function Mover MoverAt(int i)
{
    return Movers[i];
}

function SetMover(int i, Mover m)
{
    Movers[i] = m;
}

// The level is always read in the same order, so the next one asked for is
// mostly the entry after the last one found: only that one is looked at.
function bool NextPlaced(HProp p)
{
    while (PlacedHint < NumPlaced && Placed[PlacedHint] == None)
        PlacedHint++;
    if (PlacedHint >= NumPlaced)
    {
        PlacedHint = 0;
        while (PlacedHint < NumPlaced && Placed[PlacedHint] == None)
            PlacedHint++;
    }
    if (PlacedHint >= NumPlaced || Placed[PlacedHint] != p)
        return false;
    PlacedHint++;
    return true;
}

function bool IsPlaced(HProp p)
{
    local int i, k;

    k = PlacedHint;
    for (i = 0; i < NumPlaced; i++)
    {
        if (k >= NumPlaced)
            k = 0;
        if (Placed[k] == p)
        {
            PlacedHint = k + 1;
            return true;
        }
        k++;
    }
    return false;
}

// False: no room left. An entry is never pushed out, the guest's game
// would take that item for one it threw out itself.
function bool AddPlaced(HProp p)
{
    local int i;

    if (NumPlaced < ArrayCount(Placed))
    {
        Placed[NumPlaced++] = p;
        return true;
    }
    for (i = 0; i < NumPlaced; i++)
        if (Placed[i] == None)
        {
            Placed[i] = p;
            return true;
        }
    return false;
}

function ClearPlaced()
{
    local int i;

    for (i = 0; i < NumPlaced; i++)
        Placed[i] = None;
    NumPlaced = 0;
    PlacedHint = 0;
}

defaultproperties
{
    bHidden=True
}
