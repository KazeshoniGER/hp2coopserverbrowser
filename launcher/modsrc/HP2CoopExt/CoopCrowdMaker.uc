//================================================================================
// CoopCrowdMaker - makes one creature of a generator of the map, as that would
// (CoopExtCrowd: in the guest's game the one the host's generator has made).
// It makes nothing by itself.
//================================================================================

class CoopCrowdMaker extends CreatureGenerator;

function PostBeginPlay()
{
    Super(HPawn).PostBeginPlay();
    SetCollision(false, false, false);
}

event OnResolveGameState();

function Tick(float DeltaTime);

function bool CameraCanSeeYou(vector Loc)
{
    return false;
}

// Creature k of g, at its place slot.
function Make(CreatureGenerator g, int slot, int k)
{
    BaseCreatureToSpawn[0] = g.BaseCreatureToSpawn[k];
    BaseCreatureGroundSpeed[0] = g.BaseCreatureGroundSpeed[k];
    BaseCreatureLife[0] = g.BaseCreatureLife[k];
    BaseCreatureAnim[0] = g.BaseCreatureAnim[k];
    BaseBumpLineSet[0] = g.BaseBumpLineSet[k];
    HowManyBaseCreatures = 1;
    FirstPP = g.FirstPP;
    DuplicateFirstPP = g.DuplicateFirstPP;
    bSpawnDuplicate = g.bSpawnDuplicate;
    bCaptureHarry = g.bCaptureHarry;
    bSetBlockActors = g.bSetBlockActors;
    bSetBlockPlayers = g.bSetBlockPlayers;
    bSetCollideActors = g.bSetCollideActors;
    TriggerWaitingTime = 0;
    bOff = false;
    Creatures[0] = None;
    NumCreatures = 0;
    GenerateCreature();
    g.Creatures[slot] = Creatures[0];
    g.TotalLifes[slot] = TotalLifes[0];
    g.Lifes[slot] = 0;
    g.PreviousBaseCreatureIndex = k;
    Creatures[0] = None;
}

defaultproperties
{
    bHidden=True
    bCollideWorld=False
    Physics=PHYS_None
}
