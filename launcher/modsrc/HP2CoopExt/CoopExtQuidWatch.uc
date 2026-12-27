//================================================================================
// CoopExtQuidWatch - watching the partner's Quidditch match live
// (CoopExtMatch). The player's game sends what its player sees: its broom
// figure (place, speed, turn, animations), its view (camera and field of
// view), the other figures (seeker, snitch, bludgers, chasers ...) and the
// display (progress bar, score, health) and which line was just spoken
// (commentator, players, crowd, taunts). The watcher's game only shows it:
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
const WOOSHES = 4;         // QuidditchPawn's NUM_WOOSH_SOUNDS
const PASSES = 250.0;      // player: a swish nearer to the view is one past it (180, and a little late)
const VOICE_GAP = 0.5;     // watcher: at most one line of a speaker in this time

// who speaks
const V_COMMENT = 1;
const V_PLAYER = 2;
const V_CROWD = 3;
const V_TAUNT = 4;

// both sides: the other figures of the match
var int NumAI;
var bool bCollected;

// player side
var float HarryAt, AIAt, HudAt;
var int NextAI;
var vector SentLoc[32];
var float SentAt[32];
var float SaidAt[5];         // the last line sent of each speaker (V_...)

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
var name MoveWas[33];         // player: see Started; watcher: Moves as they were said
var float FrameWas[33];
var int Moves[33];
var byte ANew[32];            // a one-off move just began
var byte AStill[32];          // this figure's own logic stands still
var name StillState;          // ... the state's name then
var bool bHudSeen;
var float CryAt[103];         // ... of kicks and hits (Loud)
var float SwishWas[33];       // player: when the next swish may come (each figure's own clock)
var int Swishes[33];          // swishes of the brooms so far (0-9)
var byte bSharp[33];                // player: the figure's last swish was a sharp turn
var byte AChase[32], AChases[32];  // watcher: goes after somebody, and shown
var bool bDrink, bDrinks;     // watcher: the partner drinks a potion, and shown
var float VoiceAt[5];        // the last line heard of each speaker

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
    {
        SendHud(now);
        SendVoices();
    }
}

// The lines are chosen by chance in each game: the watcher hears the ones
// spoken in the player's game. Only the line's place in the game's own
// lists is sent.
function SendVoices()
{
    local QuidditchDirector d;
    local int a, h, v;

    d = Director();
    if (d == None)
        return;
    if (d.Commentator != None && d.Commentator.fNextTimeACommentCanBeSaid != SaidAt[V_COMMENT])
    {
        SaidAt[V_COMMENT] = d.Commentator.fNextTimeACommentCanBeSaid;
        if (d.Commentator.CoopSaid(a, h, v))
            SendVoice(V_COMMENT, a, h, v, "-");
    }
    if (d.PlayerDialogMgr != None && d.PlayerDialogMgr.fNextTimeALineCanBeSaid != SaidAt[V_PLAYER])
    {
        SaidAt[V_PLAYER] = d.PlayerDialogMgr.fNextTimeALineCanBeSaid;
        if (d.PlayerDialogMgr.CurrentSpeakingPlayer != None && d.PlayerDialogMgr.CoopSaid(a, h, v))
            SendVoice(V_PLAYER, a, h, v, string(d.PlayerDialogMgr.CurrentSpeakingPlayer.Name));
    }
    if (d.CrowdDialogMgr != None && d.CrowdDialogMgr.fNextTimeALineCanBeSaid != SaidAt[V_CROWD])
    {
        SaidAt[V_CROWD] = d.CrowdDialogMgr.fNextTimeALineCanBeSaid;
        if (d.CrowdDialogMgr.CurrentSpeakingCrowd != None && d.CrowdDialogMgr.CoopSaid(a, h, v))
            SendVoice(V_CROWD, a, h, v, string(d.CrowdDialogMgr.CurrentSpeakingCrowd.Name));
    }
    if (d.TauntMgr != None && d.TauntMgr.fNextTimeALineCanBeSaid != SaidAt[V_TAUNT])
    {
        SaidAt[V_TAUNT] = d.TauntMgr.fNextTimeALineCanBeSaid;
        if (d.TauntMgr.CoopSaid(a, h, v))
            SendVoice(V_TAUNT, a, h, v, "-");
    }
}

function SendVoice(int who, int a, int h, int v, string speaker)
{
    Mgr.SendPeer("MQV|"$MatchMap$"|"$who$"|"$a$"|"$h$"|"$v$"|"$speaker);
}

// Player: figure k (0: ours) has begun its one-off move again: the name
// alone does not say so.
function int Started(int k, Pawn p)
{
    if (OneOff(p.AnimSequence) && p.AnimSequence != 'Hang' && p.AnimSequence == MoveWas[k] && p.AnimFrame < FrameWas[k])
        Moves[k] = (Moves[k] + 1) % 10;
    MoveWas[k] = p.AnimSequence;
    FrameWas[k] = p.AnimFrame;
    return Moves[k];
}

// Player: the broom of figure k has swished again (it has set the time for
// the next one).
function int Swished(int k, float nextOne)
{
    if (nextOne != SwishWas[k])
    {
        if (nextOne > Mgr.Level.TimeSeconds)
            Swishes[k] = (Swishes[k] + 1) % 10;
        SwishWas[k] = nextOne;
    }
    return Swishes[k];
}

// The last number of a figure: its one-off moves, ten times its swishes, and
// 100 if it goes after somebody (Harry: drinks; a player: the last swish was a
// sharp turn, not one past the view).
function int Doing(int k, Pawn p)
{
    local int v;

    v = Started(k, p);
    if (BroomHarry(p) != None)
    {
        v += 10 * Swished(k, BroomHarry(p).fNextTimeSafeToWoosh);
        if (BroomHarry(p).HarryAnimChannel != None && BroomHarry(p).HarryAnimChannel.IsInState('stateDrinkWiggenwell'))
            v += 100;
    }
    else if (QuidditchPlayer(p) != None)
    {
        v = Swishes[k];
        if (Swished(k, QuidditchPlayer(p).fNextTimeSafeToWoosh) != v)
            bSharp[k] = byte(Mgr.Player.Cam == None || VSize(p.Location - Mgr.Player.Cam.Location) > PASSES);
        v = Moves[k] + 10 * Swishes[k] + 100 * bSharp[k];
    }
    else if (QuidditchPawn(p) != None)
    {
        v += 10 * Swished(k, QuidditchPawn(p).fNextTimeSafeToWoosh);
        if (p.IsInState('Pursue'))
            v += 100;
    }
    return v;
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
        $"|"$V3(v.Location)$"|"$R3(v.Rotation)$"|"$int(h.FOVAngle)$"|"$Doing(0, h));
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
            $","$(p.Rotation.Pitch & 65535)$","$(p.Rotation.Yaw & 65535)$","$(p.Rotation.Roll & 65535)$","$p.AnimSequence$","$B(p.bHidden)$","$Doing(i + 1, p);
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
    // no field stays empty: an empty last one would not be counted
    snitch = "-|0|0|0|0|0|0";
    trail = "-";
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
        snitch = string(sn.fApparentScale)$"|"$B(sn.bFlashing)$"|"$B(sn.bJerking)$"|"$B(sn.bAltTrailScheme)
            $"|"$V3(sn.DestJerkOffset);
        if (sn.HoopTrail != None)
        {
            stage = sn.HoopTrail.CurrentStage;
            trail = B(sn.HoopTrail.IsInState('TrailOn'));
        }
    }
    Mgr.SendPeer("MQS|"$MatchMap$"|"$bar$"|"$flash$"|"$d.GryffScore$"|"$d.OpponentScore
        $"|"$Mgr.Player.GetHealthCount()$"|"$sh$"|"$snitch$"|"$stage$"|"$trail$"|"$B(d.bInTrench));
}

function string V3(vector v)
{
    return int(v.X)$"|"$int(v.Y)$"|"$int(v.Z);
}

function string R3(rotator r)
{
    return (r.Pitch & 65535)$"|"$(r.Yaw & 65535)$"|"$(r.Roll & 65535);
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
    HoldUs(h);
    // our broom figure shows the partner's flight: with the partner's broom
    // model. It stays so after the match too: the catch and the result
    // cutscene show the partner's win or loss (the next map sets ours again).
    class'CoopCharacters'.static.ApplyBroom(h, Mgr.RemoteChar);
    // no progress, scoring, comments or trench run of its own
    d.Disable('Tick');
    d.SetTimer(0, false);
    d.bCanReachForSnitch = false;
    Quiet(d);
    for (i = 0; i < NumAI; i++)
        HoldStill(i);
    Mgr.LogMsg("quidditch: our match stands still, showing "$Mgr.RemoteName$"'s");
}

// Our figure does not fly itself: no keys, no bumps, no harm.
function HoldUs(BroomHarry h)
{
    h.GotoState('stateCutIdle');
    h.SetPhysics(PHYS_None);
    h.SetCollision(false, false, false);
    h.bCollideWorld = false;
    h.SetInvincible(true);
    h.Acceleration = vect(0,0,0);
    // (only flying clears them; set, no move would play)
    h.bHit = false;
    h.bHitWall = false;
}

// A cutscene moves this figure right now.
function bool InScene(Pawn p)
{
    if (QuidditchPawn(p) != None)
        return QuidditchPawn(p).bCapturedByCutScene;
    return QuidditchPlayer(p) != None && QuidditchPlayer(p).bCapturedByCutScene;
}

function SwishNotBefore(Pawn p, float t)
{
    if (QuidditchPawn(p) != None)
        QuidditchPawn(p).fNextTimeSafeToWoosh = t;
    else if (QuidditchPlayer(p) != None)
        QuidditchPlayer(p).fNextTimeSafeToWoosh = t;
}

// The figure's own logic stands still. A cutscene that lets it go starts it
// again: every frame anew. False: a cutscene has it, it is left alone.
function bool HoldStill(int i)
{
    local Pawn p;

    p = Kept.AI[i];
    if (p == None || p.bDeleteMe || InScene(p))
        return false;
    // (its Tick goes on: the swishes are the partner's)
    SwishNotBefore(p, Mgr.Level.TimeSeconds + 1);
    if (AStill[i] != 0 && p.GetStateName() == StillState && !p.bInterpolating && p.Physics == PHYS_None)
        return true;
    AIOldState[i] = p.GetStateName();
    AIOldPhys[i] = p.Physics;
    p.GotoState('');
    StillState = p.GetStateName();
    if (QuidditchPawn(p) != None)
        QuidditchPawn(p).StopFlyingOnPath();
    else if (QuidditchPlayer(p) != None)
        QuidditchPlayer(p).StopFlyingOnPath();
    p.bInterpolating = false;
    p.SetPhysics(PHYS_None);
    p.bCollideWorld = false;
    p.SetCollision(false, false, false);
    p.Acceleration = vect(0,0,0);
    AStill[i] = 1;
    return true;
}

// No lines and no trench run of its own (the match's start, a cutscene
// while we watch, sets their timers).
function Quiet(QuidditchDirector d)
{
    if (d.TimerRate > 0)
        d.SetTimer(0, false);
    if (d.Commentator != None && !d.Commentator.bMute)
        d.Commentator.SetMute(true);
    if (d.PlayerDialogMgr != None && d.PlayerDialogMgr.TimerRate > 0)
        d.PlayerDialogMgr.StopDialog();
    if (d.CrowdDialogMgr != None && d.CrowdDialogMgr.TimerRate > 0)
        d.CrowdDialogMgr.StopDialog();
    if (d.TauntMgr != None && d.TauntMgr.TimerRate > 0)
        d.TauntMgr.StopTaunts();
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
    {
        d.Enable('Tick');
        if (d.Commentator != None)
            d.Commentator.SetMute(false);
        if (d.PlayerDialogMgr != None)
            d.PlayerDialogMgr.StartDialog();
        if (d.CrowdDialogMgr != None)
            d.CrowdDialogMgr.StartDialog();
        if (d.TauntMgr != None)
            d.TauntMgr.StartTaunts();
    }
    for (i = 0; i < NumAI; i++)
    {
        p = Kept.AI[i];
        if (p == None || p.bDeleteMe || AStill[i] == 0 || InScene(p))
            continue;
        AStill[i] = 0;
        SwishNotBefore(p, Mgr.Level.TimeSeconds);
        AChase[i] = 0;
        if (AChases[i] != 0)
            ShowChase(i, QuidditchPawn(p));
        p.bCollideWorld = true;
        p.SetCollision(true, false, false);
        p.SetPhysics(AIOldPhys[i]);
        if (AIOldState[i] != '' && AIOldState[i] != StillState && AIOldState[i] != p.Class.Name)
            p.GotoState(AIOldState[i]);
    }
    if (h == None)
        return;
    bDrink = false;
    if (bDrinks)
        ShowDrink(h);
    h.SetCollision(bOldCollide, bOldBlockActors, bOldBlockPlayers);
    h.bCollideWorld = bOldCollideWorld;
    h.SetInvincible(bOldInvincible);
    h.FOVAngle = OldFOV;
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
    // (a cutscene that lets our figure go makes it fly: the trench run's)
    if (h.IsInState('PlayerWalking'))
        HoldUs(h);
    now = Mgr.Level.TimeSeconds;
    d.bCanReachForSnitch = false;
    Quiet(d);
    if (bHarrySeen)
    {
        Follow(h, HLoc, HVel, now - HAt, dt);
        h.SetRotation(HRot);
        h.Velocity = HVel;
        h.Acceleration = vect(0,0,0);
        h.bAuxBoost = bBoost;
        // one-off moves (kick, bump, catch ...): the steady flight follows
        // from the turn and speed (DeterminePrimaryAnim)
        if (bNewAnim && HAnim == 'Hang')
            h.LoopAnim(HAnim, 1.0, 0.2);
        else if (bNewAnim && OneOff(HAnim))
            h.PlayAnim(HAnim, 1.0, 0.2);
        if (bNewAnim && HAnim == 'Fall' && Loud(35))
        {
            Cheer(d, 0, CT_Aw);
            Cheer(d, 2, CT_Aw);
        }
        bNewAnim = false;
        if (HSec != h.SecondaryAnim)
            h.SetSecondaryAnimation(HSec, , 1.0);
        if (bDrink != bDrinks && (bDrinks || Loud(37)))
            ShowDrink(h);
        if (HFov > 0)
        {
            h.FOVAngle = HFov;
        }
        cam.FixVel = HVel;
    }
    for (i = 0; i < NumAI; i++)
        if (HoldStill(i) && ASeen[i] != 0)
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

// The potion as cHarryAnimChannel shows it. What it does to health and stock
// comes from the partner's game.
function ShowDrink(BroomHarry h)
{
    bDrinks = bDrink;
    if (h.HarryAnimChannel == None)
        return;
    if (!bDrinks)
    {
        h.DropCarryingActor();
        if (Kept.Bottle != None)
            Kept.Bottle.Destroy();
        Kept.Bottle = None;
        h.PlaySound(Sound'health_boost1', SLOT_None);
        return;
    }
    if (Kept.Bottle == None)
        Kept.Bottle = h.Spawn(class'WWellGreenBottle', h, , , h.Rotation);
    if (Kept.Bottle != None)
    {
        h.ActorToCarry = Kept.Bottle;
        h.AttachCarryActor('bip01 L Forearm');
    }
    h.HarryAnimType = AT_Combine;
    h.HarryAnimChannel.PlayAnim('DrinkPotion', , 0.4);
    h.PlaySound(Sound'gulping2', SLOT_None);
}

// A Bludger that goes after somebody hums (QuidditchPawn.Pursue).
function ShowChase(int i, QuidditchPawn p)
{
    AChases[i] = AChase[i];
    if (p == None)
        return;
    if (AChases[i] != 0)
    {
        if (p.PursuitSound != None && p.PursuitSound != p.FlyingSound)
            p.PlaySound(p.PursuitSound, SLOT_Misc, 1.0, , 10000.0);
        else if (p.FlyingSound != None)
            p.PlaySound(p.FlyingSound, SLOT_Misc, 2.0, , 10000.0, 1.5);
    }
    else if (p.FlyingSound != None)
        p.PlaySound(p.FlyingSound, SLOT_Misc, 1.0, , 10000.0);
    else if (p.PursuitSound != None)
        p.StopSound(p.PursuitSound, SLOT_Misc);
}

function ShowAI(int i, float since, float dt)
{
    local Pawn p;

    p = Kept.AI[i];
    Follow(p, ALoc[i], AVel[i], since, dt);
    p.SetRotation(ARot[i]);
    p.Velocity = AVel[i];
    if (OneOff(AAnim[i]) && AAnim[i] != 'Hang')
    {
        // a kick or a bump happens once
        if (ANew[i] != 0)
            p.PlayAnim(AAnim[i], 1.0, 0.15);
    }
    else if (AAnim[i] != '' && AAnim[i] != 'None' && p.AnimSequence != AAnim[i])
        p.LoopAnim(AAnim[i], 1.0, 0.15);
    ANew[i] = 0;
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
    if (AChase[i] != AChases[i] && !p.bHidden && Loud(38 + i))
        ShowChase(i, QuidditchPawn(p));
}

// The broom figure's one-off moves; anything else is not played.
function bool OneOff(name a)
{
    return a == 'KickLeft' || a == 'KickRight' || a == 'PushLeft' || a == 'PushRight'
        || a == 'Bump' || a == 'React' || a == 'Look' || a == 'Catch' || a == 'Miss'
        || a == 'Fall' || a == 'Hang';
}

function bool Kick(name a)
{
    return a == 'KickLeft' || a == 'KickRight' || a == 'PushLeft' || a == 'PushRight';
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
    local int does;
    local BroomHarry h;

    HLoc = PeerVec(parts[4], parts[5], parts[6], 1000000);
    HVel = PeerVec(parts[7], parts[8], parts[9], 10000);
    HRot = PeerRot(parts[10], parts[11], parts[12]);
    a = Mgr.PeerAnim(parts[13]);
    does = Clamp(int(parts[23]), 0, 199);
    if (a != HAnim || does % 10 != Moves[0])
        bNewAnim = true;
    Moves[0] = does % 10;
    h = BroomHarry(Mgr.Player);
    if (does / 10 % 10 != Swishes[0])
    {
        Swishes[0] = does / 10 % 10;
        if (bHarrySeen && h != None && Loud(70))
            h.PlaySound(h.SlowWooshSounds[Rand(5)], SLOT_Misc, 1.0, , 1000.0, RandRange(1.0, 1.5));
    }
    bDrink = does >= 100;
    HAnim = a;
    // (one the figure does not have only fills the log)
    if (HAnim != '' && Mgr.Player != None && !Mgr.Player.HasAnim(HAnim))
        HAnim = '';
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

// MQA: a batch of the other figures, "name,x,y,z,vx,vy,vz,pitch,yaw,roll,anim,hidden,move".
function PeerAI(out string parts[24], int n)
{
    local string f[24];
    local int k, i, does;
    local name a;
    local QuidditchPlayer q;
    local bool bNew;

    for (k = 4; k < n && k < 4 + AI_BATCH; k++)
    {
        if (Mgr.StrSplit(parts[k], ",", f) < 13)
            continue;
        i = FindAI(f[0]);
        if (i < 0)
            continue;
        ALoc[i] = PeerVec(f[1], f[2], f[3], 1000000);
        AVel[i] = PeerVec(f[4], f[5], f[6], 10000);
        ARot[i] = PeerRot(f[7], f[8], f[9]);
        a = Mgr.PeerAnim(f[10]);
        q = QuidditchPlayer(Kept.AI[i]);
        does = Clamp(int(f[12]), 0, 199);
        bNew = a != AAnim[i] || does % 10 != Moves[i + 1];
        Moves[i + 1] = does % 10;
        if (does / 10 % 10 != Swishes[i + 1])
        {
            Swishes[i + 1] = does / 10 % 10;
            // (in a scene it makes its own)
            if (ASeen[i] != 0 && !InScene(Kept.AI[i]) && Loud(71 + i))
                Swish(Kept.AI[i], does >= 100);
        }
        AChase[i] = byte(q == None && does >= 100);
        if (bNew && q != None && Kick(a) && Loud(3 + i))
            q.PlaySound(q.Emotes[q.eSex % 2].KickEmotes[Rand(8)], SLOT_Talk, , true);
        // (the Seeker's come with its health)
        if (bNew && q != None && q != Director().Seeker && (a == 'Bump' || a == 'React') && Loud(3 + i))
            q.PlaySound(q.HitSounds[Rand(3)], SLOT_Interact, 0.7, , 1000.0, RandRange(0.8, 1.2));
        if (bNew)
            ANew[i] = 1;
        AAnim[i] = a;
        if (a != '' && !Kept.AI[i].HasAnim(a))
            AAnim[i] = '';
        AHide[i] = 0;
        if (f[11] == "1")
            AHide[i] = 1;
        AAt[i] = Mgr.Level.TimeSeconds;
        ASeen[i] = 1;
    }
}

// A broom turns sharply, or a ball passes close by the player's view.
function Swish(Pawn p, bool bTurn)
{
    if (QuidditchPlayer(p) != None && !bTurn)
        p.PlaySound(QuidditchPlayer(p).WooshSounds[Rand(WOOSHES)], SLOT_Misc, 0.7, , 500.0, RandRange(0.8, 1.2));
    else if (QuidditchPlayer(p) != None)
        p.PlaySound(QuidditchPlayer(p).SlowWooshSounds[Rand(5)], SLOT_Misc, 1.0, , 1000.0, RandRange(1.0, 1.5));
    else if (QuidditchPawn(p) != None)
        p.PlaySound(QuidditchPawn(p).WooshSounds[Rand(WOOSHES)], SLOT_Interface, 0.8, , 500.0, RandRange(0.8, 1.2));
}

// A figure cries out only so often, whatever the partner's game says.
function bool Loud(int who)
{
    if (CryAt[who] > 0 && Mgr.Level.TimeSeconds - CryAt[who] < VOICE_GAP)
        return false;
    CryAt[who] = Mgr.Level.TimeSeconds;
    return true;
}

// The stands on a goal, as the director makes them (0 = Gryffindor,
// 1 = the other house, 2 = neither).
function Goal(QuidditchDirector d, int team, int other)
{
    if (!Loud(2))
        return;
    if (d.ProgressBar != None && d.ProgressBar.nPercentFull > 98)
    {
        Cheer(d, 0, CT_Coax);
        Cheer(d, 2, CT_Coax);
        return;
    }
    Cheer(d, team, CT_Cheer);
    Cheer(d, 2, CT_Cheer);
    Cheer(d, other, CT_Boo);
}

function Cheer(QuidditchDirector d, int team, QuidditchCrowd.CheerType t)
{
    if (d.bHasCrowds && d.Crowds[team] != None)
        d.Crowds[team].Cheer(t);
}

// MQS: the display as on the partner's screen.
function PeerHud(out string parts[24])
{
    local QuidditchDirector d;
    local BroomHarry h;
    local float sh;
    local int v;
    local Snitch sn;

    d = Director();
    if (d == None)
        return;
    if (d.ProgressBar != None)
    {
        v = Clamp(int(parts[4]), 0, 100);
        if (v != d.ProgressBar.nPercentFull)
            d.ProgressBar.SetProgress(v, v < d.ProgressBar.nPercentFull && Loud(36), 1.0);
        if ((parts[5] == "1") != d.ProgressBar.bFlashing)
            d.ProgressBar.SetFlashing(parts[5] == "1");
    }
    v = Clamp(int(parts[6]), 0, 2000);
    if (v != d.GryffScore)
    {
        if (bHudSeen && v > d.GryffScore)
            Goal(d, 0, 1);
        d.GryffScore = v;
        if (d.ScoreBoard != None)
            d.ScoreBoard.SetGryffindorScore(v);
    }
    v = Clamp(int(parts[7]), 0, 2000);
    if (v != d.OpponentScore)
    {
        if (bHudSeen && v > d.OpponentScore)
            Goal(d, 1, 0);
        d.OpponentScore = v;
        if (d.ScoreBoard != None)
            d.ScoreBoard.SetOpponentScore(v);
    }
    v = Clamp(int(parts[8]), 1, 1000);
    if (v != Mgr.Player.GetHealthCount())
    {
        h = BroomHarry(Mgr.Player);
        if (bHudSeen && h != None && v < h.GetHealthCount() && Loud(0))
        {
            h.PlaySound(h.HurtSound[Rand(15)], SLOT_Talk, , true);
            h.PlaySound(h.HitSounds[Rand(3)], SLOT_Interact, 0.7, , 1000.0, RandRange(0.8, 1.2));
        }
        Mgr.Player.SetHealth(v);
    }
    if (d.Seeker != None)
    {
        sh = FClamp(Mgr.PeerFloat(parts[9], 1000), 0, 100);
        if (bHudSeen && sh < d.Seeker.fHealth - 1.5 && Loud(1))
        {
            d.Seeker.PlaySound(d.Seeker.Emotes[d.Seeker.eSex % 2].OuchEmotes[Rand(8)], SLOT_Talk, , true);
            d.Seeker.PlaySound(d.Seeker.HitSounds[Rand(3)], SLOT_Interact, 0.7, , 1000.0, RandRange(0.8, 1.2));
        }
        d.Seeker.fHealth = sh;
        // the bar ends itself once it reads 0 (before the first message the
        // frozen seeker may have had none): bring it back as in the
        // player's game
        if (d.Seeker.fHealth > 0 && d.SeekerHealthBar != None
            && !d.SeekerHealthBar.IsInState('DisplayEnemyHealth'))
            d.SeekerHealthBar.Start(d.Seeker);
    }
    bHudSeen = true;
    // (the last part of the final match)
    if (parts[19] == "1" && !d.bInTrench)
    {
        d.bInTrench = true;
        if (d.Commentator != None)
            d.Commentator.SetVolume(0.5);
    }
    sn = d.Snitch;
    if (sn == None || parts[10] == "-")
        return;
    sn.SetApparentScale(FClamp(Mgr.PeerFloat(parts[10], 100), 0.05, 10));
    if ((parts[11] == "1") != sn.bFlashing)
        sn.SetFlashing(parts[11] == "1");
    if ((parts[12] == "1") != sn.bJerking)
        sn.SetJerking(parts[12] == "1");
    if (sn.bJerking)
        sn.DestJerkOffset = PeerVec(parts[14], parts[15], parts[16], 40);
    if ((parts[13] == "1") != sn.bAltTrailScheme)
        sn.SetAltTrail(parts[13] == "1");
    if (sn.HoopTrail != None)
    {
        sn.HoopTrail.CurrentStage = Clamp(int(parts[17]), 1, 5);
        if (parts[18] == "1" && sn.HoopTrail.IsInState('TrailOff'))
            sn.HoopTrail.GotoState('TrailOn');
        else if (parts[18] == "0" && sn.HoopTrail.IsInState('TrailOn'))
            sn.HoopTrail.GotoState('TrailOff');
    }
}

// MQV: a line spoken in the partner's game: the same one from the same
// figure here. The numbers only point into the game's own lists.
function PeerVoice(out string parts[24])
{
    local QuidditchDirector d;
    local QuidditchCrowd c;
    local int who, a, h, v, i;
    local Sound s;

    d = Director();
    who = int(parts[4]);
    if (d == None || who < V_COMMENT || who > V_TAUNT
        || Mgr.Level.TimeSeconds - VoiceAt[who] < VOICE_GAP && VoiceAt[who] > 0)
        return;
    VoiceAt[who] = Mgr.Level.TimeSeconds;
    a = int(parts[5]);
    h = int(parts[6]);
    v = int(parts[7]);
    if (who == V_COMMENT && d.Commentator != None)
    {
        s = d.Commentator.CoopLine(a, h, v);
        if (s != None)
            d.Commentator.PlaySound(s, SLOT_Talk, d.Commentator.fVolume, , 20000.0);
    }
    else if (who == V_PLAYER && d.PlayerDialogMgr != None)
    {
        s = d.PlayerDialogMgr.CoopLine(a, h, v);
        i = FindAI(parts[8]);
        if (s != None && i >= 0)
            Kept.AI[i].PlaySound(s, SLOT_Talk, 0.333, , 5000.0);
    }
    else if (who == V_CROWD && d.CrowdDialogMgr != None)
    {
        s = d.CrowdDialogMgr.CoopLine(a, h, v);
        if (s != None)
            for (c = d.CrowdDialogMgr.SpeakingCrowds; c != None; c = c.NextSpeakingCrowd)
                if (string(c.Name) == parts[8])
                {
                    c.PlaySound(s, SLOT_Talk, 0.28, , 5000.0);
                    break;
                }
    }
    else if (who == V_TAUNT && d.TauntMgr != None)
    {
        s = d.TauntMgr.CoopLine(a, h, v);
        if (s != None && h == 0)
            Mgr.Player.PlaySound(s, SLOT_Talk, 1.0);
        else if (s != None && d.Seeker != None)
            d.Seeker.PlaySound(s, SLOT_Talk, 1.0);
    }
    if (s != None && Mgr.MayPeerSay())
        Mgr.LogMsg("quidditch: line "$who$" "$s.Name);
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
