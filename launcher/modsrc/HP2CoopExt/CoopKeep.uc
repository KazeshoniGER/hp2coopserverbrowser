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
var Mover TestDoor;             // CoopExtPlayTest
var CutScene CutSeen[160];
var CutScene MoreDeferred[4];  // those after DeferredCut
var CutScene DeferredCut;     // our held cutscene, plays after the partner's
var CutScene PendingCut;      // held here, we wait (frozen)
var CutScene BarrierCut;
var CutScene AloneCut;        // playing without the partner: skipping needs no vote
var CutScene OwnTalk;         // CoopExtTalk: the small talk we walked into
var CutScene NextTalk;        // ... ours, waiting until SideTalk has ended
var CutScene SideTalk;        // ... the partner's, playing here beside us
var CoopStandIn Mate, Lens;
var CutScene CutKnown[160];   // the cutscenes whose script was read (CutFacts)

// CoopExtFoes
var HChar Foes[128];
var byte FoeAsleep[128];      // a copy: its state and movement before, to wake it after a load
var name FoeState[128];
var byte FoePhys[128];

// CoopExtCrowd
var CoopCrowdMaker Maker;
var HChar Walkers[256];
var CreatureGenerator Gens[64];

// CoopExtGoodies
var HProp Placed[1000];       // here when the map started, or kept for this game alone
var int NumPlaced, PlacedHint; // entries used; where the search starts
var HProp Item[256];          // thrown out with the partner here: the same in both games

var ChocolateFrog Frogs[32];

// CoopExtShots
var Actor Seen[256];          // shots already sent or not ours
var Actor Mirror[32];         // shots from the partner

// CoopExtMatch
var Duellist DuelOp;     // the opponent, kept from the start
var ParticleFX HChargeFX;      // the glow on the partner's wand
var CoopExtWatchCam WatchCam;
var HProp Bottle;              // watching: what the partner's figure drinks from
var baseWand WatchWand;        // an unseen wand at the partner's figure: its spells' size and position

// CoopExtQuidWatch
var Pawn AI[32];

// CoopExtWorld
var Mover Movers[512];
var Triggers Trigs[256];

// CoopExtCounts
var CoopCountEar Ears[40];
var CountdownTimerManager Clocks[8]; // (CoopExtTimers)
var ChallengeScoreManager Score;    // (CoopExtTimers)

// CoopExtSpawns
var CoopSpawnEar SpawnEars[64];

// CoopExtObstacles
var Actor Obst[256];
var BoulderChase Roller;

// CoopExtGates
var Trigger Held[32];         // triggers of doors that wait for both players
var CoopDoorWait Waits[32];   // doors that wait themselves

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

// No spell does anything to it any more.
function NoSpell(Actor a)
{
    a.eVulnerableToSpell = SPELL_None;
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
