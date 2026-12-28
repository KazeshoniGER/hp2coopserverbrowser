//================================================================================
// CoopCharacters - character models for the HP2 Coop Launcher.
// Part of HP2CoopExt.u; HGame reaches it through the CoopExt hooks.
//
// Only the visible model changes. Collision, controls and spells stay
// Harry's, so the game plays exactly the same. The launcher builds every
// game character its own copy of the model with a wand bone and its own
// animation set: Harry's movements on the character's own bone lengths
// (launcher/retarget.go). Models still moved with Harry's animations are
// lifted with PrePivot so their feet stay on the floor.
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

// Only ids from the list above are accepted (remote input is untrusted).
static function string Sanitize(string id)
{
    local string m, sk;
    local float s, h;
    if (Lookup(id, m, s, h, sk))
        return Caps(id);
    return "HARRY";
}

// The animation set for a model: a retargeted model (<pkg>.skCoop<x>Mesh)
// has its own (<pkg>.skCoop<x>Anims), the others are moved with Harry's.
static function Animation AnimsFor(Mesh M)
{
    local string s;
    local Animation a;

    s = string(M);
    if (InStr(s, ".skCoop") > 0 && Right(s, 4) ~= "Mesh")
    {
        a = Animation(DynamicLoadObject(Left(s, Len(s) - 4) $ "Anims", class'Animation'));
        if (a != None)
            return a;
    }
    return Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation'));
}

// Skins a map or a trigger put on the figure for Harry's own model (his
// Quidditch robe). They go by number, whatever model it has.
static function bool HasForeignSkins(Actor A)
{
    local int i;

    if (A.Skins.Length > 0)
        return true;
    for (i = 2; i < 8; i++)
        if (A.MultiSkins[i] != None)
            return true;
    return false;
}

static function ClearSkins(Actor A)
{
    local int i;

    A.Skins.Empty();
    for (i = 2; i < 8; i++)
        A.MultiSkins[i] = None;
}

// Harry's own models keep them, every other model loses them.
static function bool Bare(Actor A)
{
    if (A == None || A.Mesh == None || A.Mesh.Name == 'skharryMesh' || A.Mesh.Name == 'skharryquidMesh' || !HasForeignSkins(A))
        return false;
    ClearSkins(A);
    return true;
}

// The channels for eyes, eyebrows, mouth and upper body know their bones by
// number. Every model counts them differently: kept over a change of the model
// they would move the wrong ones (a figure upright on its broom, a mouth on
// the forehead). The game makes the mouth's and the eyebrows' again with the
// next spoken line; the upper body's: CoopRebindAnimChannel,
// CoopPuppet.ClearSpineChan.
static function Rechannel(Actor A)
{
    local Pawn p;
    local bool bBlinks;

    if (A.MouthChannel != None)
    {
        A.MouthChannel.Destroy();
        A.MouthChannel = None;
    }
    p = Pawn(A);
    if (p == None)
        return;
    if (p.FacialAnimChannel != None)
    {
        p.FacialAnimChannel.Destroy();
        p.FacialAnimChannel = None;
    }
    bBlinks = p.bDoEyeBlinks;
    if (p.EyeBlinkAnimChannel != None)
    {
        bBlinks = p.EyeBlinkAnimChannel.bBlinksEnabled;
        p.EyeBlinkAnimChannel.Destroy();
        p.EyeBlinkAnimChannel = None;
    }
    // (not every model has eyelids)
    if (p.bDoEyeBlinks && p.BoneNumber(p.EyeRootBoneName) > 0 && p.HasAnim(p.EyeCloseAnimName))
        p.EnableEyeBlinks(true);
    if (p.EyeBlinkAnimChannel != None)
        p.EyeBlinkAnimChannel.bBlinksEnabled = bBlinks;
}

// Quidditch: the broom figure takes the character's broom model: the
// character's own model with Harry's broom (launcher/broom.go), or one of
// the game's broom models. All of them have Harry's broom animations, so
// the figure flies with all of his moves. Only names from the generated
// list are ever loaded.
static function bool ApplyBroom(Actor A, string id)
{
    local Mesh M;
    local vector pivot;
    local string meshName, skinBase;
    local float scale, height;
    local Texture T0, T1;

    if (A == None)
        return false;
    id = Sanitize(id);
    M = Mesh(DynamicLoadObject(class'CoopCharacterList'.static.BroomMesh(id), class'Mesh'));
    if (M == None)
        return false;
    // a look (student skins) on the character's own model
    if (InStr(string(M), ".skCoop") > 0 && Lookup(id, meshName, scale, height, skinBase) && skinBase != "")
    {
        T0 = Texture(DynamicLoadObject(skinBase $ "0", class'Texture'));
        T1 = Texture(DynamicLoadObject(skinBase $ "1", class'Texture'));
    }
    if (A.Mesh == M && A.MultiSkins[0] == T0 && A.MultiSkins[1] == T1)
    {
        Bare(A);
        return false;
    }
    if (A.Mesh != M)
        ClearSkins(A);
    A.Mesh = M;
    A.LinkSkelAnim(None);
    Rechannel(A);
    if (harry(A) != None)
        harry(A).CoopRebindAnimChannel(None);
    A.MultiSkins[0] = T0;
    A.MultiSkins[1] = T1;
    A.DrawScale = 1.0;
    pivot = A.PrePivot;
    pivot.Z = 0;
    A.PrePivot = pivot;
    // (the new model stands with its arms out until something plays)
    if (BroomHarry(A) != None)
    {
        BroomHarry(A).PrimaryAnim = 'hover';
        BroomHarry(A).SecondaryAnim = 'None';
        A.LoopAnim('hover');
    }
    return true;
}

// Apply a character model to an actor. Returns true if the model changed.
// bForce: link the animations again even if the model is already set (a
// loaded save restores the model, but not the linked animations).
static function bool Apply(Actor A, string id, Mesh HarryMesh, optional bool bForce)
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
        if (HarryMesh != None && (A.Mesh != HarryMesh || bForce))
        {
            if (A.Mesh != HarryMesh)
                ClearSkins(A);
            A.Mesh = HarryMesh;
            A.LinkSkelAnim(None);
            Rechannel(A);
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
        return Apply(A, "HARRY", HarryMesh, bForce);
    }
    if (skinBase != "")
    {
        T0 = Texture(DynamicLoadObject(skinBase $ "0", class'Texture'));
        T1 = Texture(DynamicLoadObject(skinBase $ "1", class'Texture'));
    }
    if (A.Mesh == M && A.MultiSkins[0] == T0 && A.MultiSkins[1] == T1 && !bForce)
    {
        Bare(A);
        return false;
    }
    if (A.Mesh != M)
        ClearSkins(A);
    else
        Bare(A);

    A.MultiSkins[0] = T0;
    A.MultiSkins[1] = T1;

    A.Mesh = M;
    A.LinkSkelAnim(AnimsFor(M));
    Rechannel(A);
    A.DrawScale = scale;
    pivot = A.PrePivot;
    pivot.Z = height - HARRY_HEIGHT;
    A.PrePivot = pivot;
    return true;
}
