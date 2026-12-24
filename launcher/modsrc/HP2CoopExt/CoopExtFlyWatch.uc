//================================================================================
// CoopExtFlyWatch - watching the partner fly the car (Extended Mod's flying
// car level, CoopExtMatch). The player's game sends what its player sees:
// the car (place, speed, turn, animation, boost) and its view (camera and
// field of view), and the display (car health, boost, muggle meter).
// The watcher's game only shows it: its car steers nothing, takes no hits
// and is not seen by searchlights (captured, as in a cutscene), it flies
// where the partner's car flies; so it passes the same triggers and the
// same lightning, wind, clouds, sounds and hints happen in both games.
// Cutscenes (plane, second part, crash, end) play in both games anyway
// (CoopExtCutscene); while one plays the car and the view are left to it.
// Nothing from the partner creates anything: the numbers are clamped and
// only the car's own animations are played.
//================================================================================

class CoopExtFlyWatch extends Object;

var CoopManager Mgr;
var string MatchMap;

const CAR_EVERY = 0.05;    // player: the car and the view, 20 a second
const HUD_EVERY = 0.2;     // player: the display
const AHEAD = 0.3;         // watcher: at most this long carried on from the last pose
const SNAP = 600;          // watcher: further away than this jumps there
const LIGHTS_EVERY = 1.0;  // both: the searchlights' swing
const FLASH_NEAR = 4000;   // watcher: the lightning flash comes from one this near

// player side
var float CarAt, HudAt;
var float LightsAt;        // both sides
var float HeldSince;       // our car stands still outside a cutscene since

// watcher side
var bool bFrozen;
var bool bCarSeen, bNewAnim, bBoost, bHudSeen;
var bool bShock;           // the partner's car was just hit
var float ShownAt[4];      // see MayShow
var vector CLoc, CVel;
var rotator CRot;
var float CAt, CFov;
var name CAnim;
var float LastHealth, LastSight;
var bool bHints;           // the hints speak although our car is held

function Init(CoopManager m, string map)
{
    Mgr = m;
    MatchMap = map;
}

function FlyingCarHarry Car()
{
    return FlyingCarHarry(Mgr.Player);
}

// ---------------------------------------------------------------- player

function PlayerTick()
{
    local float now;
    local FlyingCarHarry c;

    c = Car();
    if (c == None)
        return;
    now = Mgr.Level.TimeSeconds;
    // a save made while we watched holds our car still: it flies again
    // (not between two cutscenes of a chain)
    if (c.bIsCaptured && c.Physics == PHYS_None && !Mgr.InCutscene() && !Mgr.GetExt().CutsceneHeld())
    {
        if (HeldSince == 0)
            HeldSince = now;
        else if (now - HeldSince > 1.5)
        {
            HeldSince = 0;
            CarReset(c);
        }
    }
    else
        HeldSince = 0;
    if (now - CarAt >= CAR_EVERY)
        SendCar(c, now);
    if (now - HudAt >= HUD_EVERY)
        SendHud(c, now);
}

function SendCar(FlyingCarHarry c, float now)
{
    local Actor v;

    CarAt = now;
    // what our screen shows: the camera, or a cutscene's camera
    v = c.ViewTarget;
    if (v == None)
        v = c.Cam;
    if (v == None)
        v = c;
    Mgr.SendPeer("MFH|"$MatchMap$"|"$V3(c.Location)$"|"$V3(c.Velocity)$"|"$R3(c.Rotation)
        $"|"$c.AnimSequence$"|"$B(c.Trail != None && c.Trail.bEmit)
        $"|"$V3(v.Location)$"|"$R3(v.Rotation)$"|"$int(c.FOVAngle));
}

function SendHud(FlyingCarHarry c, float now)
{
    HudAt = now;
    Mgr.SendPeer("MFS|"$MatchMap$"|"$int(c.GetCarHealth() * 10)$"|"$int(c.GetCurBoostCharge() * 1000)
        $"|"$int(c.GetSightLevel() * 10)$"|"$B(c.bBoostExpired || c.IsInState('stateShock'))
        $"|"$B(c.IsInState('stateShock'))$"|"$Swing(now));
}

// How long the searchlights have been swinging (all those that swing from
// the level's start do so together), now and then; else "-".
function string Swing(float now)
{
    local DD39Searchlight l;

    if (now - LightsAt < LIGHTS_EVERY)
        return "-";
    LightsAt = now;
    foreach Mgr.AllActors(class'DD39Searchlight', l)
        if (l.bStartedOnLoad && l.IsInState('Swinging'))
            return string(l.ElapsedTime);
    return "-";
}

// Our searchlights turn to where they are in the player's game.
function PeerSwing(string s)
{
    local DD39Searchlight l;
    local float t, off;

    if (s == "-" || (LightsAt > 0 && Mgr.Level.TimeSeconds - LightsAt < LIGHTS_EVERY * 0.5))
        return;
    LightsAt = Mgr.Level.TimeSeconds;
    t = FClamp(Mgr.PeerFloat(s, 100000), 0, 100000);
    foreach Mgr.AllActors(class'DD39Searchlight', l)
        if (l.bStartedOnLoad && l.IsInState('Swinging'))
        {
            off = t - l.ElapsedTime;
            if (Abs(off) > 0.05)
                l.SwingTick(off);
        }
}

function string V3(vector v)
{
    return int(v.X)$"|"$int(v.Y)$"|"$int(v.Z);
}

function string R3(rotator r)
{
    return r.Pitch$"|"$r.Yaw$"|"$r.Roll;
}

function string B(bool b)
{
    if (b)
        return "1";
    return "0";
}

// ---------------------------------------------------------------- both

// Our car flies again by itself (the partner left, or a save made while we
// watched was loaded and we play now).
function CarReset(FlyingCarHarry c)
{
    Hints(false);
    class'CoopSubtitles'.static.Hide(HPHud(c.myHUD));
    c.bIsCaptured = false;
    c.SetCollision(c.default.bCollideActors, c.default.bBlockActors, c.default.bBlockPlayers);
    c.bCollideWorld = c.default.bCollideWorld;
    c.SetPhysics(PHYS_Flying);
    c.GotoState('PlayerWalking');
    if (c.Director != None)
        c.Director.SetCameraToFollowGuide();
    Mgr.LogMsg("flight: our car flies again");
}

// ---------------------------------------------------------------- watcher

// Our car steers nothing and takes no hits; it still touches the
// triggers on its way (lightning, wind, hints happen as in the player's
// game). A cutscene's "Release Harry" lets it go: held again here.
function Hold(FlyingCarHarry c)
{
    if (!bFrozen)
    {
        bFrozen = true;
        Mgr.LogMsg("flight: our car stands still, showing "$Mgr.RemoteName$"'s");
    }
    c.bIsCaptured = true;
    if (!c.IsInState('stateCutIdle'))
        c.GotoState('stateCutIdle');
    if (c.Physics != PHYS_None)
        c.SetPhysics(PHYS_None);
    c.bCollideWorld = false;
    if (c.bBlockActors || c.bBlockPlayers || !c.bCollideActors)
        c.SetCollision(true, false, false);
    c.Acceleration = vect(0,0,0);
}

// Spoken hints keep quiet while Harry is held (as in a cutscene). Ours is
// held all the time: they speak as in the player's game, outside cutscenes.
function Hints(bool on)
{
    local PopupTrigger p;

    if (bHints == on)
        return;
    bHints = on;
    foreach Mgr.AllActors(class'PopupTrigger', p)
        p.bDoNothingIfHarryCaptured = !on;
}

function Unfreeze()
{
    local FlyingCarHarry c;

    if (!bFrozen)
        return;
    bFrozen = false;
    c = Car();
    if (c == None)
        return;
    c.FOVAngle = c.DesiredFOV;
    CarReset(c);
}

function WatchTick(float dt, CoopExtWatchCam cam)
{
    local FlyingCarHarry c;
    local CoopSubtitles subs;
    local float now;

    c = Car();
    if (c == None || HPHud(c.myHUD) == None || HPHud(c.myHUD).managerCutScene == None)
        return;
    Hold(c);
    Hints(!Mgr.InCutscene());
    subs = class'CoopSubtitles'.static.Show(HPHud(c.myHUD));
    if (subs == None)
        return;
    if (Mgr.InCutscene())
        subs.bHintsOnly = false;
    else
        subs.HintsOnly();
    if (!bCarSeen)
        return;
    now = Mgr.Level.TimeSeconds;
    Follow(c, now - CAt, dt);
    c.SetRotation(CRot);
    c.Velocity = CVel;
    if (bNewAnim && CAnim != c.AnimSequence)
    {
        if (CAnim == 'Flying' || CAnim == 'flyingeratic' || CAnim == 'Hang')
            c.LoopAnim(CAnim, 1.0, 0.2);
        else
            c.PlayAnim(CAnim, 1.0, 0.2);
    }
    bNewAnim = false;
    if (CFov > 0)
    {
        c.FOVAngle = CFov;
    }
    cam.FixVel = CVel;
}

// Toward where the partner's game has it now (its last pose, carried on
// with its speed for a moment); moved, not put there, so that it touches
// what lies on its way.
function Follow(FlyingCarHarry c, float since, float dt)
{
    local vector want;

    want = CLoc + CVel * FClamp(since, 0, AHEAD);
    if (VSize(want - c.Location) > SNAP)
        c.SetLocation(want);
    else
        c.Move((want - c.Location) * FClamp(dt * 15.0, 0.0, 1.0));
}

// The car's own animations; anything else is not played.
function name CarAnim(string s)
{
    if (s == "Flying")
        return 'Flying';
    if (s == "flyingeratic")
        return 'flyingeratic';
    if (s == "Bump")
        return 'Bump';
    if (s == "React")
        return 'React';
    if (s == "Fall")
        return 'Fall';
    if (s == "Hang")
        return 'Hang';
    return '';
}

// MFH: the partner's car and view.
function PeerCar(out string parts[24], CoopExtWatchCam cam)
{
    local FlyingCarHarry c;
    local name a;
    local bool b;

    CLoc = PeerVec(parts[4], parts[5], parts[6], 1000000);
    CVel = PeerVec(parts[7], parts[8], parts[9], 10000);
    CRot = PeerRot(parts[10], parts[11], parts[12]);
    a = CarAnim(parts[13]);
    if (a != '' && a != CAnim)
    {
        CAnim = a;
        bNewAnim = true;
    }
    b = parts[14] == "1";
    c = Car();
    if (b != bBoost && !MayShow(0, 0.5))
        b = bBoost;
    if (c != None && c.Trail != None && b != bBoost)
    {
        c.Trail.bEmit = b;
        if (b)
            c.PlayBoostSound();
        else
            c.bBoostPlaying = false;
    }
    bBoost = b;
    CAt = Mgr.Level.TimeSeconds;
    bCarSeen = true;
    if (cam != None)
    {
        cam.FixLoc = PeerVec(parts[15], parts[16], parts[17], 1000000);
        cam.FixRot = PeerRot(parts[18], parts[19], parts[20]);
        cam.FixAt = CAt;
        cam.bFixed = true;
    }
    CFov = FClamp(Mgr.PeerFloat(parts[21], 1000), 0, 150);
    if (CFov < 30)
        CFov = 0;
}

// Watching: another flash or sound of kind i, as the partner's game says.
// Not faster than a flight has them, and not while the game stands still
// (actors destroyed in a pause pile up).
function bool MayShow(int i, float gap)
{
    if (Mgr.Level.Pauser != "" || (Mgr.Level.TimeSeconds < ShownAt[i] && ShownAt[i] - Mgr.Level.TimeSeconds <= gap))
        return false;
    ShownAt[i] = Mgr.Level.TimeSeconds + gap;
    return true;
}

// MFS: the display as on the partner's screen; a hit or a sighting there
// flashes and sounds here too.
function PeerHud(out string parts[24])
{
    local FlyingCarHarry c;
    local float health, sight;

    c = Car();
    if (c == None)
        return;
    health = FClamp(Mgr.PeerFloat(parts[4], 10000) / 10.0, 0, 100);
    sight = FClamp(Mgr.PeerFloat(parts[6], 10000) / 10.0, 0, 100);
    if (bHudSeen && health < LastHealth - 0.5 && MayShow(1, 1.5))
        Flash(c);
    // the engine stalls until the shock is over (not on the last hit)
    if ((parts[8] == "1") != bShock && MayShow(2, 0.5))
    {
        bShock = !bShock;
        if (bShock)
        {
            c.AmbientSound = None;
            c.PlayShockedSound();
        }
        else
            c.AmbientSound = c.CarSound;
    }
    PeerSwing(parts[9]);
    if (bHudSeen && sight > LastSight + 0.5 && c.MuggleMeter != None && MayShow(3, 0.5))
        c.MuggleMeter.PlayMeterSound();
    LastHealth = health;
    LastSight = sight;
    bHudSeen = true;
    c.CarHealth = health;
    c.SightLevel = sight;
    c.fBoostCharge = FClamp(Mgr.PeerFloat(parts[5], 10000) / 1000.0, 0, 1);
    c.bBoostExpired = parts[7] == "1";
}

// The lightning's flash and thunder, from the bolt nearest to our car.
function Flash(FlyingCarHarry c)
{
    local FlyingFordLightning l, best;
    local float d, bestD;

    bestD = FLASH_NEAR;
    foreach Mgr.AllActors(class'FlyingFordLightning', l)
    {
        d = VSize(l.Location - c.Location);
        if (d < bestD)
        {
            bestD = d;
            best = l;
        }
    }
    if (best != None)
        best.DoFlashEffect();
}

function vector PeerVec(string x, string y, string z, float lim)
{
    local vector v;

    v.X = Mgr.PeerFloat(x, lim);
    v.Y = Mgr.PeerFloat(y, lim);
    v.Z = Mgr.PeerFloat(z, lim);
    return v;
}

function rotator PeerRot(string p, string y, string r)
{
    local rotator o;

    o.Pitch = int(p) & 65535;
    o.Yaw = int(y) & 65535;
    o.Roll = int(r) & 65535;
    return o;
}
