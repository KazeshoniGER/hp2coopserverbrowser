//================================================================================
// CoopExtQuidWatch - watching the partner's Quidditch match live
// (CoopExtMatch). The player's game sends what its player sees: its broom
// figure (place, speed, turn, animations), its view (camera and field of
// view), the other figures (seeker, snitch, bludgers, chasers ...) and the
// display (progress bar, score, health). The watcher's game only shows it:
// its own match stands still (the director's logic, the figures' logic, the
// timers), its broom figure takes no hits and plays the partner's flight,
// the camera stands where the partner's camera stands.
// Nothing from the partner creates anything: only figures that are already
// in our level are moved, by their name, the numbers are clamped and only
// known animations are played for one-off moves.
//================================================================================

class CoopExtQuidWatch extends Object;

var CoopManager Mgr;
var CoopKeep Kept;
var string MatchMap;

const MAX_AI = 32;
const HARRY_EVERY = 0.05;  // player: our figure and view, 20 a second
const AI_EVERY = 0.05;     // player: a batch of other figures
const AI_BATCH = 8;
const HUD_EVERY = 0.2;     // player: the display
const AHEAD = 0.3;         // watcher: at most this long carried on from the last pose
const SNAP = 600;          // watcher: further away than this jumps there

// both sides: the other figures of the match
var int NumAI;
var bool bCollected;

// player side
var float HarryAt, AIAt, HudAt;
var int NextAI;
var vector SentLoc[32];
var float SentAt[32];

// watcher side
var bool bFrozen;
var name OldState;
var Actor.EPhysics OldPhys;
var float OldAirSpeed, OldFOV;
var bool bOldCollide, bOldBlockActors, bOldBlockPlayers, bOldCollideWorld, bOldInvincible;
var name AIOldState[32];
var Actor.EPhysics AIOldPhys[32];
var bool bHarrySeen, bNewAnim, bBoost;
var vector HLoc, HVel;
var rotator HRot;
var float HAt, HFov;
var name HAnim, HSec;
var vector ALoc[32], AVel[32];
var rotator ARot[32];
var float AAt[32];
var name AAnim[32];
var byte ASeen[32], AHide[32];

function Init(CoopManager m, string map)
{
    Mgr = m;
    MatchMap = map;
}

function QuidditchDirector Director()
{
    local QuidditchDirector d;

    foreach Mgr.AllActors(class'QuidditchDirector', d)
        return d;
    return None;
}

// The other figures of the match (the camera's helper is not one).
function Collect()
{
    local Pawn p;

    bCollected = true;
    NumAI = 0;
    foreach Mgr.AllActors(class'Pawn', p)
        if ((p.IsA('QuidditchPawn') || p.IsA('QuidditchPlayer')) && !p.IsA('QuidditchCameraTarget') && NumAI < MAX_AI)
        {
            Kept.AI[NumAI] = p;
            NumAI++;
        }
    Mgr.LogMsg("quidditch: "$NumAI$" other figures");
}

function int FindAI(string n)
{
    local int i;

    for (i = 0; i < NumAI; i++)
        if (Kept.AI[i] != None && !Kept.AI[i].bDeleteMe && string(Kept.AI[i].Name) == n)
            return i;
    return -1;
}

// ---------------------------------------------------------------- player

function PlayerTick()
{
    local float now;

    if (!bCollected)
        Collect();
    now = Mgr.Level.TimeSeconds;
    if (now - HarryAt >= HARRY_EVERY)
        SendHarry(now);
    if (now - AIAt >= AI_EVERY)
        SendAI(now);
    if (now - HudAt >= HUD_EVERY)
        SendHud(now);
}

function SendHarry(float now)
{
    local BroomHarry h;
    local Actor v;

    h = BroomHarry(Mgr.Player);
    if (h == None)
        return;
    HarryAt = now;
    // what our screen shows: the camera, or a cutscene's camera
    v = h.ViewTarget;
    if (v == None)
        v = h.Cam;
    if (v == None)
        v = h;
    Mgr.SendPeer("MQH|"$MatchMap$"|"$V3(h.Location)$"|"$V3(h.Velocity)$"|"$R3(h.Rotation)
        $"|"$h.AnimSequence$"|"$h.SecondaryAnim$"|"$B(h.bBroomBoost != 0 || h.bAuxBoost)
        $"|"$V3(v.Location)$"|"$R3(v.Rotation)$"|"$int(h.FOVAngle));
}

// A batch of the other figures; their speed from where we last sent them
// (on their paths the engine moves them without a speed).
function SendAI(float now)
{
    local string s;
    local int i, k, sent;
    local Pawn p;
    local vector vel;

    AIAt = now;
    if (NumAI == 0)
        return;
    for (k = 0; k < NumAI && sent < AI_BATCH; k++)
    {
        i = (NextAI + k) % NumAI;
        p = Kept.AI[i];
        if (p == None || p.bDeleteMe)
            continue;
        vel = vect(0,0,0);
        if (SentAt[i] > 0 && now - SentAt[i] > 0.01 && now - SentAt[i] < 1.0)
            vel = (p.Location - SentLoc[i]) / (now - SentAt[i]);
        SentLoc[i] = p.Location;
        SentAt[i] = now;
        s = s$"|"$string(p.Name)$","$int(p.Location.X)$","$int(p.Location.Y)$","$int(p.Location.Z)
            $","$int(vel.X)$","$int(vel.Y)$","$int(vel.Z)
            $","$p.Rotation.Pitch$","$p.Rotation.Yaw$","$p.Rotation.Roll$","$p.AnimSequence$","$B(p.bHidden);
        sent++;
    }
    NextAI = (NextAI + k) % NumAI;
    if (s != "")
        Mgr.SendStream("MQA|"$NextAI, "MQA|"$MatchMap$s);
}

function SendHud(float now)
{
    local QuidditchDirector d;
    local int bar, sh, stage;
    local string flash, trail;
    local Snitch sn;
    local string snitch;

    HudAt = now;
    d = Director();
    if (d == None)
        return;
    if (d.ProgressBar != None)
    {
        bar = d.ProgressBar.nPercentFull;
        flash = B(d.ProgressBar.bFlashing);
    }
    if (d.Seeker != None)
        sh = int(d.Seeker.fHealth + 0.99);   // never 0 while above 0
    sn = d.Snitch;
    if (sn != None)
    {
        snitch = string(sn.fApparentScale)$"|"$B(sn.bFlashing)$"|"$B(sn.bJerking)$"|"$B(sn.bAltTrailScheme);
        if (sn.HoopTrail != None)
        {
            stage = sn.HoopTrail.CurrentStage;
            trail = B(sn.HoopTrail.IsInState('TrailOn'));
        }
    }
    else
        snitch = "|||";
    Mgr.SendPeer("MQS|"$MatchMap$"|"$bar$"|"$flash$"|"$d.GryffScore$"|"$d.OpponentScore
        $"|"$Mgr.Player.GetHealthCount()$"|"$sh$"|"$snitch$"|"$stage$"|"$trail);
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

// ---------------------------------------------------------------- watcher

// Our match stands still: our figure, the other figures and the director
// only show what the partner's game sends.
function Freeze()
{
    local BroomHarry h;
    local QuidditchDirector d;
    local Pawn p;
    local int i;

    h = BroomHarry(Mgr.Player);
    d = Director();
    if (h == None || d == None)
        return;
    if (!bCollected)
        Collect();
    bFrozen = true;
    OldState = h.GetStateName();
    OldPhys = h.Physics;
    OldAirSpeed = h.AirSpeed;
    OldFOV = h.FOVAngle;
    bOldCollide = h.bCollideActors;
    bOldBlockActors = h.bBlockActors;
    bOldBlockPlayers = h.bBlockPlayers;
    bOldCollideWorld = h.bCollideWorld;
    bOldInvincible = h.bInvincible;
    h.GotoState('stateCutIdle');
    h.SetPhysics(PHYS_None);
    h.SetCollision(false, false, false);
    h.bCollideWorld = false;
    h.SetInvincible(true);
    h.Acceleration = vect(0,0,0);
    // our broom figure shows the partner's flight: with the partner's broom
    // model. It stays so after the match too: the catch and the result
    // cutscene show the partner's win or loss (the next map sets ours again).
    class'CoopCharacters'.static.ApplyBroom(h, Mgr.RemoteChar);
    // no progress, scoring, comments or trench run of its own
    d.Disable('Tick');
    d.SetTimer(0, false);
    d.bCanReachForSnitch = false;
    for (i = 0; i < NumAI; i++)
    {
        p = Kept.AI[i];
        if (p == None || p.bDeleteMe)
            continue;
        AIOldState[i] = p.GetStateName();
        AIOldPhys[i] = p.Physics;
        p.GotoState('');
        if (QuidditchPawn(p) != None)
            QuidditchPawn(p).StopFlyingOnPath();
        else if (QuidditchPlayer(p) != None)
            QuidditchPlayer(p).StopFlyingOnPath();
        p.bInterpolating = false;
        p.SetPhysics(PHYS_None);
        p.bCollideWorld = false;
        p.SetCollision(false, false, false);
        p.Acceleration = vect(0,0,0);
    }
    Mgr.LogMsg("quidditch: our match stands still, showing "$Mgr.RemoteName$"'s");
}

// Our match moves again (its end follows, or the partner left).
function Unfreeze()
{
    local BroomHarry h;
    local QuidditchDirector d;
    local Pawn p;
    local int i;

    if (!bFrozen)
        return;
    bFrozen = false;
    h = BroomHarry(Mgr.Player);
    d = Director();
    if (d != None)
        d.Enable('Tick');
    for (i = 0; i < NumAI; i++)
    {
        p = Kept.AI[i];
        if (p == None || p.bDeleteMe)
            continue;
        p.bCollideWorld = true;
        p.SetCollision(true, false, false);
        p.SetPhysics(AIOldPhys[i]);
        if (AIOldState[i] != '' && AIOldState[i] != p.Class.Name)
            p.GotoState(AIOldState[i]);
    }
    if (h == None)
        return;
    h.SetCollision(bOldCollide, bOldBlockActors, bOldBlockPlayers);
    h.bCollideWorld = bOldCollideWorld;
    h.SetInvincible(bOldInvincible);
    h.FOVAngle = OldFOV;
    h.DesiredFOV = OldFOV;
    h.AirSpeed = OldAirSpeed;
    h.SetPhysics(OldPhys);
    h.GotoState(OldState);
}

function WatchTick(float dt, CoopExtWatchCam cam)
{
    local BroomHarry h;
    local QuidditchDirector d;
    local float now;
    local int i;

    if (!bFrozen)
        Freeze();
    h = BroomHarry(Mgr.Player);
    d = Director();
    if (!bFrozen || h == None || d == None)
        return;
    now = Mgr.Level.TimeSeconds;
    d.bCanReachForSnitch = false;
    if (bHarrySeen)
    {
        Follow(h, HLoc, HVel, now - HAt, dt);
        h.SetRotation(HRot);
        h.Velocity = HVel;
        h.Acceleration = vect(0,0,0);
        h.bAuxBoost = bBoost;
        // one-off moves (kick, bump, catch ...): the steady flight follows
        // from the turn and speed (DeterminePrimaryAnim)
        if (bNewAnim && OneOff(HAnim))
            h.PlayAnim(HAnim, 1.0, 0.2);
        bNewAnim = false;
        if (HSec != h.SecondaryAnim)
            h.SetSecondaryAnimation(HSec, , 1.0);
        if (HFov > 0)
        {
            h.FOVAngle = HFov;
            h.DesiredFOV = HFov;
        }
        cam.FixVel = HVel;
    }
    for (i = 0; i < NumAI; i++)
        if (ASeen[i] != 0 && Kept.AI[i] != None && !Kept.AI[i].bDeleteMe)
            ShowAI(i, now - AAt[i], dt);
}

// Toward where the partner's game has it now (its last pose, carried on
// with its speed for a moment).
function Follow(Actor a, vector loc, vector vel, float since, float dt)
{
    local vector want;

    want = loc + vel * FClamp(since, 0, AHEAD);
    if (VSize(want - a.Location) > SNAP)
        a.SetLocation(want);
    else
        a.SetLocation(a.Location + (want - a.Location) * FClamp(dt * 15.0, 0.0, 1.0));
}

function ShowAI(int i, float since, float dt)
{
    local Pawn p;

    p = Kept.AI[i];
    Follow(p, ALoc[i], AVel[i], since, dt);
    p.SetRotation(ARot[i]);
    p.Velocity = AVel[i];
    if (AAnim[i] != '' && AAnim[i] != 'None' && p.AnimSequence != AAnim[i])
        p.LoopAnim(AAnim[i], 1.0, 0.15);
    if ((AHide[i] != 0) != p.bHidden)
    {
        if (QuidditchPawn(p) != None)
        {
            if (AHide[i] != 0)
                QuidditchPawn(p).Hide();
            else
                QuidditchPawn(p).Show();
        }
        else
            p.bHidden = AHide[i] != 0;
    }
}

// The broom figure's one-off moves; anything else is not played.
function bool OneOff(name a)
{
    return a == 'KickLeft' || a == 'KickRight' || a == 'PushLeft' || a == 'PushRight'
        || a == 'Bump' || a == 'React' || a == 'Look' || a == 'Catch' || a == 'Miss'
        || a == 'Fall' || a == 'Hang';
}

// The secondary animations the game uses on the broom.
function name SecAnim(string s)
{
    if (s == "GrabAttemptRight")
        return 'GrabAttemptRight';
    if (s == "Hold")
        return 'Hold';
    return 'None';
}

// MQH: the partner's figure and view.
function PeerHarry(out string parts[24], CoopExtWatchCam cam)
{
    local name a;
    local vector v;

    HLoc = PeerVec(parts[4], parts[5], parts[6], 1000000);
    HVel = PeerVec(parts[7], parts[8], parts[9], 10000);
    HRot = PeerRot(parts[10], parts[11], parts[12]);
    a = Mgr.PeerAnim(parts[13]);
    if (a != HAnim)
        bNewAnim = true;
    HAnim = a;
    HSec = SecAnim(parts[14]);
    bBoost = parts[15] == "1";
    HAt = Mgr.Level.TimeSeconds;
    bHarrySeen = true;
    if (cam != None)
    {
        v = PeerVec(parts[16], parts[17], parts[18], 1000000);
        cam.FixLoc = v;
        cam.FixRot = PeerRot(parts[19], parts[20], parts[21]);
        cam.FixAt = HAt;
        cam.bFixed = true;
    }
    HFov = FClamp(Mgr.PeerFloat(parts[22], 1000), 0, 150);
    if (HFov < 30)
        HFov = 0;
}

// MQA: a batch of the other figures, "name,x,y,z,vx,vy,vz,pitch,yaw,roll,anim,hidden".
function PeerAI(out string parts[24], int n)
{
    local string f[24];
    local int k, i;

    for (k = 4; k < n && k < 4 + AI_BATCH; k++)
    {
        if (Mgr.StrSplit(parts[k], ",", f) < 12)
            continue;
        i = FindAI(f[0]);
        if (i < 0)
            continue;
        ALoc[i] = PeerVec(f[1], f[2], f[3], 1000000);
        AVel[i] = PeerVec(f[4], f[5], f[6], 10000);
        ARot[i] = PeerRot(f[7], f[8], f[9]);
        AAnim[i] = Mgr.PeerAnim(f[10]);
        AHide[i] = 0;
        if (f[11] == "1")
            AHide[i] = 1;
        AAt[i] = Mgr.Level.TimeSeconds;
        ASeen[i] = 1;
    }
}

// MQS: the display as on the partner's screen.
function PeerHud(out string parts[24])
{
    local QuidditchDirector d;
    local int v;
    local Snitch sn;

    d = Director();
    if (d == None)
        return;
    if (d.ProgressBar != None)
    {
        v = Clamp(int(parts[4]), 0, 100);
        if (v != d.ProgressBar.nPercentFull)
            d.ProgressBar.SetProgress(v);
        if ((parts[5] == "1") != d.ProgressBar.bFlashing)
            d.ProgressBar.SetFlashing(parts[5] == "1");
    }
    v = Clamp(int(parts[6]), 0, 2000);
    if (v != d.GryffScore)
    {
        d.GryffScore = v;
        if (d.ScoreBoard != None)
            d.ScoreBoard.SetGryffindorScore(v);
    }
    v = Clamp(int(parts[7]), 0, 2000);
    if (v != d.OpponentScore)
    {
        d.OpponentScore = v;
        if (d.ScoreBoard != None)
            d.ScoreBoard.SetOpponentScore(v);
    }
    v = Clamp(int(parts[8]), 1, 1000);
    if (v != Mgr.Player.GetHealthCount())
        Mgr.Player.SetHealth(v);
    if (d.Seeker != None)
    {
        d.Seeker.fHealth = FClamp(Mgr.PeerFloat(parts[9], 1000), 0, 100);
        // the bar ends itself once it reads 0 (before the first message the
        // frozen seeker may have had none): bring it back as in the
        // player's game
        if (d.Seeker.fHealth > 0 && d.SeekerHealthBar != None
            && !d.SeekerHealthBar.IsInState('DisplayEnemyHealth'))
            d.SeekerHealthBar.Start(d.Seeker);
    }
    sn = d.Snitch;
    if (sn == None || parts[10] == "")
        return;
    sn.SetApparentScale(FClamp(Mgr.PeerFloat(parts[10], 100), 0.05, 10));
    if ((parts[11] == "1") != sn.bFlashing)
        sn.SetFlashing(parts[11] == "1");
    if ((parts[12] == "1") != sn.bJerking)
        sn.SetJerking(parts[12] == "1");
    if ((parts[13] == "1") != sn.bAltTrailScheme)
        sn.SetAltTrail(parts[13] == "1");
    if (sn.HoopTrail != None)
    {
        sn.HoopTrail.CurrentStage = Clamp(int(parts[14]), 1, 5);
        if (parts[15] == "1" && sn.HoopTrail.IsInState('TrailOff'))
            sn.HoopTrail.GotoState('TrailOn');
        else if (parts[15] == "0" && sn.HoopTrail.IsInState('TrailOn'))
            sn.HoopTrail.GotoState('TrailOff');
    }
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
