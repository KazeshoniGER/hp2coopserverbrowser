//================================================================================
// CoopStandIn - stands in for the player who walked into a small talk (see
// CoopExtTalk). The scene commands it instead of our own Harry, so nobody is
// held: it is where that player's figure is, speaks their lines from there and
// says "done" to everything else. Unseen, touches nothing.
//================================================================================

class CoopStandIn extends Actor;

const WAITS = 8;
const THERE = 60.0;           // the partner has arrived
const WALK_MAX = 6.0;         // ... or takes another way
const TURN_TIME = 0.5;

var CoopManager Mgr;
var bool bOurs;               // we walked into it, not the partner
var string Cues[8];           // said once the time is up or the partner is there
var float CueAt[8];
var Actor CueSpot[8];

function bool CutCommand(string Command, optional string cue, optional bool bFastFlag)
{
    local string what, spot;
    local Actor a;

    what = Caps(ParseDelimitedString(Command, " ", 1, false));
    if (what == "CAPTURE" || what == "RELEASE")
        return true;
    if (what == "SAY" || what == "M212SAY" || what == "TALK")
    {
        Follow();
        return CutCommand_M212Say(Command, cue, bFastFlag);
    }
    // (house points: given by the game of who walked into it)
    if (what == "ADDHPOINTSG" && bOurs && Mgr != None && Mgr.Player != None)
        Mgr.Player.CutCommand(Command);
    if (cue == "")
        return true;
    if (what == "WALKTO" || what == "RUNTO")
    {
        spot = ParseDelimitedString(Command, " ", 2, false);
        foreach AllActors(class'Actor', a)
            if (a.CutName ~= spot)
                break;
        if (a != None && !(a.CutName ~= spot))
            a = None;
    }
    if (bFastFlag || !Later(cue, a, TimeOf(Command)))
        CutCue(cue);
    return true;
}

// "FlyTo x time=3" takes three seconds.
static function float TimeOf(string Command)
{
    local int i;

    i = InStr(Caps(Command), "TIME=");
    if (i < 0)
        return TURN_TIME;
    return FClamp(float(Mid(Command, i + 5)), TURN_TIME, 10);
}

function bool Later(string cue, Actor spot, float time)
{
    local int i;

    for (i = 0; i < WAITS; i++)
        if (Cues[i] == "")
        {
            Cues[i] = cue;
            CueSpot[i] = spot;
            CueAt[i] = Level.TimeSeconds + time;
            if (spot != None)
                CueAt[i] = Level.TimeSeconds + WALK_MAX;
            return true;
        }
    return false;
}

function Follow()
{
    if (bOurs && Mgr != None && Mgr.Player != None)
        SetLocation(Mgr.Player.Location);
    else if (!bOurs && Mgr != None && Mgr.Puppet != None && !Mgr.Puppet.bHidden)
        SetLocation(Mgr.RLoc);
}

event Tick(float dt)
{
    local int i;
    local string cue;

    Follow();
    for (i = 0; i < WAITS; i++)
        if (Cues[i] != "" && (Level.TimeSeconds >= CueAt[i]
            || (CueSpot[i] != None && VSize((CueSpot[i].Location - Location) * vect(1,1,0)) < THERE)))
        {
            cue = Cues[i];
            Cues[i] = "";
            CueSpot[i] = None;
            CutCue(cue);
        }
}

// The scene is skipped: all is done at once.
function CutBypass()
{
    local int i;

    for (i = 0; i < WAITS; i++)
        CueAt[i] = 0;
    Super.CutBypass();
}

// (cues of a scene that is over)
function Forget()
{
    local int i;

    for (i = 0; i < WAITS; i++)
    {
        Cues[i] = "";
        CueSpot[i] = None;
    }
    CutNotifyActor = None;
}

defaultproperties
{
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    RemoteRole=ROLE_None
}
