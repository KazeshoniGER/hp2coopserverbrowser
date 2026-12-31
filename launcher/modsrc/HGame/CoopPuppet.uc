//================================================================================
// CoopPuppet - ghost remote Harry.
// - Z_CORRECT: bare Pawn draws skharry higher than PlayerPawn at the same Loc
// - Side offset only once at first spawn (never stick/follow local player)
// - Collision forced off (Pawn.PostBeginPlay can re-enable it)
//================================================================================

class CoopPuppet extends Pawn;

const SIDE_OFFSET = 80.0;
const Z_CORRECT = 42.0;
const OUCH_GAP = 0.5;      // seconds between two cries

var CoopPuppetWand PuppetWand;   // drawn by the engine on models with a wand bone
var ParticleFX WandFX;           // sparks at the wand tip while the partner aims
var string CharId;
var vector TargetLoc;
var vector TargetVel;
var rotator TargetRot;
var name TargetAnim;
var float TargetAnimRate;
var name TargetChanAnim;
var float TargetChanRate;
var bool bTargetChanLoop;
var string PlayerName;
var float LastPacketAge;
var AnimChannel SpineChan;
var float SpineFreeAt;     // see FreeSpine
var bool bDidFirstPlace;
// Partner is unconscious: lie down and be a spell target (revive).
var bool bDowned;
var vector DownShift;  // collision moved onto the lying body (model kept in place)
var vector DownPivot;  // the matching PrePivot change (PrePivot turns with the figure)
var float DownAt;      // when the figure fell
var CoopManager Mgr;
var float OuchAt;
var float CarriesAt;   // when it last had something in its hand (no wand then)

// Cutscene: copy the local player's pose every frame (see MirrorPose).
var Pawn MirrorOf;
var vector MirrorSpot;

event PostBeginPlay()
{
    Super.PostBeginPlay();
    DisableCollision();
    SpineChan = AnimChannel(CreateAnimChannel(class'AnimChannel', AT_Replace, 'bip01 Spine1'));
    if (SpineChan != None)
        SpineChan.SetOwner(Self);
}

function DisableCollision()
{
    SetCollision(False, False, False);
    bProjTarget = False;
}

function SetDowned(bool b, bool bTargetable)
{
    if (b == bDowned)
        return;
    bDowned = b;
    DownAt = Level.TimeSeconds;
    if (b && !bTargetable)
        PlayAnim('faint', 1.0, 0.2);
    else if (b)
    {
        // Collides with nothing, but traces (spell cursor) can hit it.
        SetCollisionSize(30.0, 30.0);
        SetCollision(true, false, false);
        bProjTarget = true;
        eVulnerableToSpell = SPELL_Flipendo;
        PlayAnim('faint', 1.0, 0.2);
    }
    else
    {
        eVulnerableToSpell = SPELL_None;
        CenterOnBody(false);
        SetCollisionSize(default.CollisionRadius, default.CollisionHeight);
        DisableCollision();
        if (HasAnim('GetUp'))
        {
            // as CoopHarry.stateCoopGettingUp (GETUP_START, GETUP_RATE): only the getting up itself
            PlayAnim('GetUp', 1.25, 0.0);
            AnimFrame = 0.67;
        }
    }
}

// A spell flying into the unconscious partner (see CoopManager.SpellHitPuppet).
event Touch(Actor Other)
{
    if (bDowned && Mgr != None && baseSpell(Other) != None)
        Mgr.SpellHitPuppet();
}

// Spells and hits do nothing to the partner's figure.
function TakeDamage(int Damage, Pawn instigatedBy, Vector hitlocation, Vector momentum, name damageType)
{
}

function vector PeerToLocal(vector peerMid)
{
    local vector v;
    v = peerMid;
    v.Z = peerMid.Z - Z_CORRECT;
    return v;
}

function SetTarget(vector L, vector V, rotator R, name Anim, float AnimRate,
                   name ChanAnim, float ChanRate, bool bChanLoop, string Name)
{
    // Always real peer pose (with height fix). No sticky side-follow.
    TargetLoc = PeerToLocal(L);
    TargetVel = V;
    TargetRot = R;
    TargetAnim = Anim;
    TargetAnimRate = AnimRate;
    TargetChanAnim = ChanAnim;
    TargetChanRate = ChanRate;
    bTargetChanLoop = bChanLoop;
    PlayerName = Name;
    LastPacketAge = 0.0;
}

// Trace world geometry under XY; returns feet-height Location (matches Z_CORRECT space).
function vector SnapFeetToFloor(vector at)
{
    local vector HitLoc, HitNorm, start, end;
    local Actor HitAct;

    start = at;
    start.Z = at.Z + 250.0;
    end = at;
    end.Z = at.Z - 1000.0;

    HitAct = Trace(HitLoc, HitNorm, end, start, false);
    if (HitAct != None)
        return HitLoc; // BSP/actor floor surface == our feet Location

    // fallback: same correction as PeerToLocal
    at.Z = at.Z - Z_CORRECT;
    return at;
}

// One-shot: beside local player, then snap to real floor under that spot.
function PlaceFirstTime(vector remoteLoc, rotator remoteRot, vector localLoc, rotator localRot)
{
    local vector flat;
    local vector dir;
    local vector p;
    local int attempt;
    local rotator tryRot;

    DisableCollision();

    flat = remoteLoc - localLoc;
    flat.Z = 0;
    if (VSize(flat) > 40.0)
        dir = Normal(flat);
    else
        dir = Normal(vect(0,1,0) << localRot);

    // Try a few side directions so we don't land past the walkable pad
    p = SnapFeetToFloor(localLoc + dir * SIDE_OFFSET);
    for (attempt = 1; attempt <= 3; attempt++)
    {
        // if we dropped more than ~a storey vs local feet, try another angle
        if (Abs(p.Z - (localLoc.Z - Z_CORRECT)) < 80.0)
            break;
        tryRot.Yaw = localRot.Yaw + attempt * 16384;
        dir = Normal(vect(0,1,0) << tryRot);
        p = SnapFeetToFloor(localLoc + dir * SIDE_OFFSET);
    }

    SetLocation(p);
    remoteRot.Pitch = 0;
    remoteRot.Roll = 0;
    SetRotation(remoteRot);
    TargetLoc = PeerToLocal(remoteLoc);
    bDidFirstPlace = true;
    bHidden = false;
}

// The upper body does nothing of its own any more. A new channel takes the
// old one's place: at most four a second, and none while the game stands still
// (the partner says what the figure does, and actors destroyed in a pause pile up).
function FreeSpine()
{
    if (Level.Pauser != "" || (Level.TimeSeconds < SpineFreeAt && SpineFreeAt - Level.TimeSeconds <= 0.25))
        return;
    SpineFreeAt = Level.TimeSeconds + 0.25;
    ClearSpineChan();
}

// (as our own figure: no eyebrows, no move of them; CoopHarry)
function PlayFacialAnim(name AnimName, bool bDefaultAnim, float TweenTime, float HoldTime)
{
    if (BoneNumber(BrowRootBoneName) > 0)
        Super.PlayFacialAnim(AnimName, bDefaultAnim, TweenTime, HoldTime);
}

function ClearSpineChan()
{
    if (SpineChan != None)
    {
        SpineChan.Destroy();
        SpineChan = None;
    }
    SpineChan = AnimChannel(CreateAnimChannel(class'AnimChannel', AT_Replace, 'bip01 Spine1'));
    if (SpineChan != None)
    {
        SpineChan.SetOwner(Self);
        if (Mesh != None && Mesh.Name != 'skharryMesh' && Mgr != None)
            SpineChan.LinkSkelAnim(Mgr.AnimsFor(Mesh));
    }
}

// Cutscene mode: stand at spot (beside P) and do exactly what P does,
// frame for frame, base and upper-body animation. None ends it.
function MirrorPose(Pawn P, vector spot)
{
    if (P == None && MirrorOf != None && SpineChan != None)
        ClearSpineChan();
    MirrorOf = P;
    MirrorSpot = PeerToLocal(spot);
}

function MirrorTick(float dt)
{
    local vector d;
    local rotator R;
    local AnimChannel src;

    d = MirrorSpot - Location;
    if (VSize(d) > 300.0)
        SetLocation(MirrorSpot);
    else if (VSize(d) > 0.5)
        SetLocation(Location + d * FClamp(dt * 14.0, 0.0, 1.0));
    R = MirrorOf.Rotation;
    R.Roll = 0;
    SetRotation(R);

    if (MirrorOf.AnimSequence != '' && HasAnim(MirrorOf.AnimSequence))
    {
        if (AnimSequence != MirrorOf.AnimSequence)
        {
            if (MirrorOf.bAnimLoop)
                LoopAnim(MirrorOf.AnimSequence, MirrorOf.AnimRate, 0.15);
            else
                PlayAnim(MirrorOf.AnimSequence, MirrorOf.AnimRate, 0.15);
        }
        AnimFrame = MirrorOf.AnimFrame;
        AnimRate = MirrorOf.AnimRate;
    }

    // Upper body (harry's channel: cast, hit, gestures)
    src = None;
    if (harry(MirrorOf) != None)
        src = harry(MirrorOf).HarryAnimChannel;
    if (SpineChan != None)
    {
        if (src == None || src.AnimSequence == '' || src.AnimSequence == 'None' || !SpineChan.HasAnim(src.AnimSequence))
        {
            if (SpineChan.AnimSequence != '' && SpineChan.AnimSequence != 'None')
                FreeSpine();
        }
        else
        {
            if (SpineChan.AnimSequence != src.AnimSequence)
                SpineChan.PlayAnim(src.AnimSequence, src.AnimRate, 0.1);
            SpineChan.AnimFrame = src.AnimFrame;
            SpineChan.AnimRate = src.AnimRate;
        }
    }
}

simulated event Tick(float dt)
{
    local vector desired;
    local vector d;
    local int yawDiff;
    local rotator newRot;
    local float blend;
    local float chanRate;

    // Pawn base may flip collision back on
    if (!bDowned && (bCollideActors || bBlockActors || bBlockPlayers))
        DisableCollision();

    UpdatePuppetWand();
    UpdateWandFX();

    if (MirrorOf != None)
    {
        MirrorTick(dt);
        return;
    }

    LastPacketAge += dt;

    if (LastPacketAge < 0.25)
        desired = TargetLoc + TargetVel * LastPacketAge;
    else
        desired = TargetLoc;
    desired += DownShift;   // lying: collision kept on the body

    blend = FClamp(dt * 14.0, 0.0, 1.0);

    d = desired - Location;
    if (VSize(d) > 800.0)
        SetLocation(desired);
    else if (VSize(d) > 1.0)
        SetLocation(Location + d * blend);

    yawDiff = (TargetRot.Yaw - Rotation.Yaw) & 65535;
    if (yawDiff > 32768)
        yawDiff -= 65536;
    newRot = Rotation;
    newRot.Yaw = (Rotation.Yaw + int(float(yawDiff) * blend)) & 65535;
    newRot.Pitch = 0;
    newRot.Roll = 0;
    SetRotation(newRot);

    if (bDowned)
    {
        // stay lying (the peer's faint has ended; do not replay it)
        // once the fall is over (the faint animation may not report its end)
        if (DownShift == vect(0,0,0) && eVulnerableToSpell != SPELL_None && Level.TimeSeconds - DownAt > 1.5)
            CenterOnBody(true);
    }
    else if (TargetAnim != '' && !HasAnim(TargetAnim))
    {
        // unknown sequence from the peer: ignore
    }
    else if (TargetAnim != '' && AnimSequence != TargetAnim)
        PlayAnim(TargetAnim, TargetAnimRate, 0.15);
    else if (bAnimFinished && TargetAnim != '' && TargetAnimRate > 0)
        PlayAnim(TargetAnim, TargetAnimRate, 0.0);

    if (SpineChan != None)
    {
        if (TargetChanAnim == '' || TargetChanAnim == 'None')
        {
            // Peer released cast / left channel idle - drop upper-body blend
            if (SpineChan.AnimSequence != '' && SpineChan.AnimSequence != 'None')
                FreeSpine();
        }
        else if (!HasAnim(TargetChanAnim))
        {
            // unknown sequence from the peer: ignore
        }
        else if (SpineChan.AnimSequence != TargetChanAnim)
        {
            chanRate = TargetChanRate;
            if (chanRate <= 0)
                chanRate = 1.0;
            if (bTargetChanLoop)
                SpineChan.LoopAnim(TargetChanAnim, chanRate, 0.2);
            else
                SpineChan.PlayAnim(TargetChanAnim, chanRate, 0.1);
        }
        else if (bTargetChanLoop && SpineChan.bAnimFinished)
        {
            SpineChan.LoopAnim(TargetChanAnim, TargetChanRate, 0.0);
        }
        else if (!bTargetChanLoop && SpineChan.bAnimFinished
                 && SpineChan.AnimSequence == TargetChanAnim)
        {
            // one-shot cast finished on peer side
            FreeSpine();
        }
    }
}

// The spell cursor marks a target at its collision: once the figure lies,
// move the collision onto the body (and the model back by the same amount,
// so it stays where it lies).
function CenterOnBody(bool bOn)
{
    local vector d;
    local rotator r;

    if (!bOn)
    {
        if (DownShift == vect(0,0,0))
            return;
        PrePivot -= DownPivot;   // undo: model back to where the figure stands
        SetLocation(Location - DownShift);
        DownShift = vect(0,0,0);
        return;
    }
    // Where the belly lies at the end of the faint animation (Harry's
    // animation, every model uses it): about 55 model units behind where
    // the figure stood (measured in the game). The height (+30) puts the
    // spell target on the body, also checked in the game.
    r = Rotation;
    r.Pitch = 0;
    r.Roll = 0;
    d = -vector(r) * (55.0 * DrawScale);
    d.Z = 30;
    if (SetLocation(Location + d))
    {
        DownShift = d;
        // The engine draws the model at Location + PrePivot turned by the
        // figure's rotation: keep the model where it lies.
        DownPivot = (-d) << Rotation;
        PrePivot += DownPivot;
    }
    log("[HP2Coop] partner lying: target moved by "$d$" ok="$(DownShift != vect(0,0,0)));
}

// Where it has what it carries.
function vector HandPlace()
{
    if (Mesh != None && BoneNumber('WeaponRight') >= 0)
        return BonePos('WeaponRight');
    return Location + vector(Rotation) * 25;
}

// Models with their own wand bone get a weapon the engine draws there, like
// the player's own wand; in cutscenes it follows the mirrored player's wand.
function UpdatePuppetWand()
{
    if (Mesh == None || BoneNumber('WeaponRight') < 0)
    {
        if (PuppetWand != None)
            PuppetWand.Destroy();
        PuppetWand = None;
        Weapon = None;
        return;
    }
    if (PuppetWand == None || PuppetWand.bDeleteMe)
    {
        PuppetWand = Spawn(class'CoopPuppetWand', self, , Location);
        if (PuppetWand == None)
            return;
    }
    Weapon = PuppetWand;
    PuppetWand.bHidden = bHidden || Level.TimeSeconds - CarriesAt < 0.2 || (MirrorOf != None && (MirrorOf.Weapon == None || MirrorOf.Weapon.bHidden));
    if (Mgr != None)
        PuppetWand.ThirdPersonScale = PuppetWand.Default.ThirdPersonScale * Mgr.WandScale(CharId);
}

// The partner's voice and wand, as the game plays them for Harry - from the
// partner's figure, with the partner's voice.
function Say(string snd)
{
    local Sound s;
    local float pitch;

    pitch = 1.0;
    if (Mgr != None && !Mgr.Player.bIsGoyle)
    {
        s = Mgr.VoiceSound(snd, True);
        if (s == None)
            pitch = Mgr.EnginePitch(True);
    }
    if (s == None)
        s = Sound(DynamicLoadObject("AllDialog."$snd, class'Sound'));
    if (s != None && !bHidden)
        PlaySound(s, SLOT_Talk, 0.75, True, , pitch);
}

function string OneOf(string a, string b, string c)
{
    local int i;

    i = Rand(3);
    if (i == 0)
        return a;
    if (i == 1)
        return b;
    return c;
}

function SayHarry(int k)
{
    Say("PC_Hry_SpellCast_0"$k$OneOf("a", "b", "c"));
}

function SayGoyle(string scene, string emote)
{
    Say("PC_AsG_"$OneOf("Adv7aSlyth_"$scene, "Emote_"$emote, "Emote_"$emote$"a"));
}

// A spell was cast: the words and the wand's sound.
function CastSounds(ESpellType t)
{
    local Sound s;
    local bool bGoyle;

    if (bHidden || Mgr == None || Mgr.Player == None)
        return;
    bGoyle = Mgr.Player.bIsGoyle;
    switch (t)
    {
      case SPELL_Alohomora:
        s = Sound'cast_Alohomora';
        if (bGoyle)
            SayGoyle("20", "12");
        else
            SayHarry(1);
        break;
      case SPELL_Flipendo:
        s = Sound'cast_Flipendo';
        if (bGoyle)
            SayGoyle("19", "08");
        else
            SayHarry(2);
        break;
      case SPELL_Lumos:
        s = Sound'cast_Lumos';
        if (bGoyle)
            SayGoyle("21", "09");
        else
            SayHarry(3);
        break;
      case SPELL_Skurge:
        s = Sound'cast_Skurge';
        if (bGoyle)
            SayGoyle("23", "10");
        else
            SayHarry(4);
        break;
      case SPELL_Diffindo:
        s = Sound'cast_Diffindo';
        if (bGoyle)
            SayGoyle("22", "11");
        else
            SayHarry(5);
        break;
      case SPELL_Rictusempra:
      case SPELL_DuelRictusempra:
        s = Sound'cast_Rictusempra';
        if (bGoyle)
            SayGoyle("18", "07");
        else
            SayHarry(6);
        break;
      case SPELL_Spongify:
        s = Sound'cast_Spongify';
        if (!bGoyle)
            SayHarry(7);
        break;
      case SPELL_DuelMimblewimble:
        s = Sound'cast_Mimblewimble';
        SayHarry(8);
        break;
      case SPELL_DuelExpelliarmus:
        SayHarry(9);
        break;
    }
    if (s != None)
        PlaySound(s, SLOT_None);
}

// The partner got hurt.
function Ouch()
{
    local Sound s, v;
    local float pitch;

    if (bHidden || Mgr == None || Mgr.Player == None || Level.TimeSeconds - OuchAt < OUCH_GAP)
        return;
    OuchAt = Level.TimeSeconds;
    if (Mgr.Player.bIsGoyle)
    {
        SayGoyle("26", "13");
        return;
    }
    pitch = Mgr.EnginePitch(True);
    s = Mgr.Player.HurtSound[Rand(15)];
    if (s != None)
        v = Mgr.VoiceSound(string(s.Name), True);
    if (v != None)
        s = v;
    PlaySound(s, SLOT_Talk, , , , pitch);
}

function SetWandFX(bool bOn)
{
    if (bOn && WandFX == None && PuppetWand != None)
    {
        WandFX = Spawn(class'baseWand'.Default.fxChargeParticleFXClass, self, , Location);
        if (WandFX == None)
            return;
        WandFX.SizeWidth.Base = 8.0;
        WandFX.SizeLength.Base = 8.0;
        WandFX.EnableEmission(True);
        PlaySound(Sound'Spell_aim', SLOT_Misc);
        PlaySound(Sound'spell_loop_nl', SLOT_Interact);
    }
    else if (!bOn && WandFX != None)
    {
        WandFX.Shutdown();   // the sparks die out, as on the player's wand
        WandFX = None;
        StopSound(Sound'spell_loop_nl', SLOT_Interact);
    }
}

function UpdateWandFX()
{
    if (WandFX == None)
        return;
    if (WandFX.bDeleteMe || PuppetWand == None || bHidden || PuppetWand.bHidden)
    {
        SetWandFX(false);
        return;
    }
    WandFX.SetLocation(WeaponLoc - (vect(0,0,20) >> WeaponRot));
}

simulated event Destroyed()
{
    SetWandFX(false);
    if (PuppetWand != None)
        PuppetWand.Destroy();
    Super.Destroyed();
}

defaultproperties
{
    DrawType=DT_Mesh
    Mesh=SkeletalMesh'HPModels.skharryMesh'
    DrawScale=1.0
    AmbientGlow=65
    bHidden=True
    bCollideActors=False
    bCollideWorld=False
    bBlockActors=False
    bBlockPlayers=False
    bProjTarget=False
    CollisionRadius=1.0
    CollisionHeight=1.0
    Physics=PHYS_None
    bStasis=False
    bAlwaysTick=True   // also moves while the game is paused (watching a duel, HP2CoopExt)
    Health=100
    RemoteRole=ROLE_None
}
