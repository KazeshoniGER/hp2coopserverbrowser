//================================================================================
// CoopCharacters - character models for the HP2 Coop Launcher.
// Part of the HP2 Coop Launcher extension of hp2-coop-multiplayer.
//
// Only the visible model changes. Collision, controls and spells stay
// Harry's, so the game plays exactly the same. Harry's animation set
// (skHarryAnims) is linked onto the new model, so it moves like Harry.
// Models taller than Harry are lifted with PrePivot so their feet stay on
// the floor.
//
// The character list comes from launcher/characters.json (generated into
// CoopCharacterList.uc at build time). Characters with looks take a skin
// variant: STUDENT1_0 .. STUDENT1_7 (skin textures <look>Tex0/Tex1).
//================================================================================

class CoopCharacters extends Object;

// Harry's own collision height (harry.uc defaultproperties).
const HARRY_HEIGHT = 42.0;

// Look up a character id from the generated CoopCharacterList. Returns
// false for unknown ids and for "harry" (= the default model).
// id may carry a look: <id>_<n> (single digit).
// height = the character's own collision height at its draw scale.
// skinBase = texture name without the 0/1 suffix, or "" for the model's own.
static function bool Lookup(string id, out string meshName, out float scale, out float height, out string skinBase)
{
    local string base;
    local int pos, variant, numLooks;

    skinBase = "";
    id = Caps(id);
    base = id;
    variant = -1;
    pos = InStr(id, "_");
    if (pos > 0)
    {
        base = Left(id, pos);
        if (Len(id) != pos + 2)
            return false;
        variant = Asc(Mid(id, pos + 1, 1)) - 48;     // single digit
        if (variant < 0 || variant > 9)
            return false;
    }
    if (base == "HARRY")
        return false;
    if (!class'CoopCharacterList'.static.Find(base, meshName, height, scale, numLooks))
        return false;
    if (numLooks > 0)
    {
        if (variant < 0)
            variant = 0;
        if (variant >= numLooks)
            return false;
        skinBase = class'CoopCharacterList'.static.LookTex(base, variant) $ "Tex";
    }
    else if (variant >= 0)
        return false;
    return true;
}

// Harry's animation names do not exist on the other models. When the
// wanted sequence is missing, pick the model's own idle/walk/run by speed.
static function name FallbackAnim(Actor A, vector vel)
{
    local float speed;
    vel.Z = 0;
    speed = VSize(vel);
    if (speed > 200.0 && A.HasAnim('Run'))
        return 'Run';
    if (speed > 10.0 && A.HasAnim('Walk'))
        return 'Walk';
    if (A.HasAnim('Idle'))
        return 'Idle';
    if (A.HasAnim('Walk'))
        return 'Walk';
    return '';
}

// Plays a fallback loop when A's current sequence is missing on its model.
// lastSet: the fallback set last time (so we keep control of it).
static function name DriveFallback(Actor A, vector vel, name lastSet)
{
    local name want;
    if (A.AnimSequence != '' && A.AnimSequence != lastSet && A.HasAnim(A.AnimSequence))
        return '';
    want = FallbackAnim(A, vel);
    if (want == '')
        return '';
    if (A.AnimSequence != want || A.bAnimFinished)
        A.LoopAnim(want, 1.0, 0.2);
    return want;
}

// Only ids from the list above are accepted (remote input is untrusted).
static function string Sanitize(string id)
{
    local string m, sk;
    local float s, h;
    if (Lookup(id, m, s, h, sk))
        return Caps(id);
    return "HARRY";
}

// Models without Harry's 'WeaponRight' bone: the engine cannot place the
// wand, so it is invisible and spells start at the wrong place (they miss
// unless you stand very close). Put the wand at the right hand instead,
// with the offset Harry's skeleton uses, pointing forward.
static function FixWeapon(Pawn P)
{
    local rotator R;

    if (P == None || P.Mesh == None || P.BoneNumber('WeaponRight') >= 0)
        return;
    if (P.BoneNumber('bip01 R Hand') >= 0)
    {
        R = P.BoneRot('bip01 R Hand');
        P.WeaponLoc = P.BonePos('bip01 R Hand') + (vect(4.636, 1.518, -0.845) >> R);
    }
    else
        P.WeaponLoc = P.Location + vector(P.Rotation) * 12 + vect(0, 0, 8);
    R = P.Rotation;
    R.Pitch = -16384;   // the wand's Z axis (spell direction) points forward
    R.Roll = 0;
    P.WeaponRot = R;
}

// Visible wand for models without 'WeaponRight' (see CoopWandProp). Call
// every tick; returns the prop to keep (None when not needed).
static function CoopWandProp UpdateWandProp(Pawn P, CoopWandProp prop, string id, bool bShow, optional bool bCutscene)
{
    local vector WX, WY, WZ, RX, RY, RZ, HX, HY, HZ, lift;

    if (P == None || P.Mesh == None || P.BoneNumber('WeaponRight') >= 0
        || P.BoneNumber('bip01 R Hand') < 0 || !bShow)
    {
        if (prop != None)
            prop.Destroy();
        return None;
    }
    if (prop == None || prop.bDeleteMe || prop.Owner != P || prop.CharId != id)
    {
        if (prop != None)
            prop.Destroy();
        prop = P.Spawn(class'CoopWandProp', P, , P.Location);
        if (prop == None)
            return None;
        // Attached the way M212 attaches accessories, so the renderer draws
        // it with the pawn. Offset = Harry's weapon bone relative to his hand.
        if (!P.AttachToBone(prop, 'bip01 R Hand'))
        {
            log("[HP2Coop] wand: AttachToBone failed");
            prop.Destroy();
            return None;
        }
        // Harry's wand pose relative to his right hand, calibrated in game
        // against the engine's WeaponLoc/WeaponRot (from his WeaponRight bone).
        // Known limit: the game moves every model's bones with Harry's
        // lengths but draws the model with its own, so on characters with
        // much longer arms (Snape, Lucius, Hagrid...) the wand sits a little
        // off the drawn hand.
        prop.CharId = id;
        prop.GripOffset = vect(4.637, 1.518, 0.844);
        prop.RelativeLocation = prop.GripOffset;
        prop.RelativeRotation.Pitch = 64975;
        prop.RelativeRotation.Yaw = 21109;
        prop.RelativeRotation.Roll = 61587;
        return prop;
    }
    // The model is drawn lifted by PrePivot (taller characters), but the
    // attachment follows the unlifted bones: shift the wand by the same lift,
    // converted into the hand's frame. Hand frame = wand frame * RelRot^-1.
    GetAxes(prop.Rotation, WX, WY, WZ);
    GetAxes(prop.RelativeRotation, RX, RY, RZ);
    HX = RX.X * WX + RY.X * WY + RZ.X * WZ;
    HY = RX.Y * WX + RY.Y * WY + RZ.Y * WZ;
    HZ = RX.Z * WX + RY.Z * WY + RZ.Z * WZ;
    lift = P.PrePivot;
    prop.RelativeLocation = prop.GripOffset + vect(1,0,0) * (lift dot HX)
        + vect(0,1,0) * (lift dot HY) + vect(0,0,1) * (lift dot HZ);

    // Spells start at the wand we show (its pose is from the last frame).
    P.WeaponLoc = prop.Location;
    P.WeaponRot = prop.Rotation;
    // In cutscenes follow the game's own wand (ShowWeapon/HideWeapon).
    prop.bHidden = P.bHidden || (bCutscene && (P.Weapon == None || P.Weapon.bHidden));
    return prop;
}

// Apply a character model to an actor. Returns true if the model changed.
static function bool Apply(Actor A, string id, Mesh HarryMesh)
{
    local string meshName, skinBase;
    local float scale, height;
    local Mesh M;
    local Texture T0, T1;
    local vector pivot;

    if (A == None)
        return false;

    if (!Lookup(id, meshName, scale, height, skinBase))
    {
        // Harry (or unknown): back to the default model.
        if (HarryMesh != None && A.Mesh != HarryMesh)
        {
            A.Mesh = HarryMesh;
            A.LinkSkelAnim(None);
            A.MultiSkins[0] = None;
            A.MultiSkins[1] = None;
            A.DrawScale = 1.0;
            pivot = A.PrePivot;
            pivot.Z = 0;
            A.PrePivot = pivot;
            return true;
        }
        return false;
    }

    M = Mesh(DynamicLoadObject(meshName, class'Mesh'));
    if (M == None)
    {
        // Model package not on this PC (e.g. an extra model the partner has
        // and we do not): show Harry instead.
        log("[HP2Coop] model " $ meshName $ " not found, using Harry");
        return Apply(A, "HARRY", HarryMesh);
    }
    if (skinBase != "")
    {
        T0 = Texture(DynamicLoadObject(skinBase $ "0", class'Texture'));
        T1 = Texture(DynamicLoadObject(skinBase $ "1", class'Texture'));
    }
    if (A.Mesh == M && A.MultiSkins[0] == T0 && A.MultiSkins[1] == T1)
        return false;

    A.MultiSkins[0] = T0;
    A.MultiSkins[1] = T1;

    A.Mesh = M;
    A.LinkSkelAnim(Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation')));
    A.DrawScale = scale;
    pivot = A.PrePivot;
    pivot.Z = height - HARRY_HEIGHT;
    A.PrePivot = pivot;
    return true;
}
