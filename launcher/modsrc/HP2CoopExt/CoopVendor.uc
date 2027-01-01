//================================================================================
// CoopVendor - the game's own sale (VendorManager) with ears for the shared
// shop: what is said, offered and sold here is told to CoopExtShop, and the
// answer to an offer comes from there. In the partner's game the same vendor's
// one draws the bar and knows where its buttons are.
// With a partner here nobody is held while they talk (bFree): the buyer walks
// about as the one who listens does, and going away ends the sale. The bar
// holds both, as long as it asks.
//================================================================================

class CoopVendor extends VendorManager;

const SOLD_TIME = 15.0;

var CoopManager Mgr;
var float SoldAt;             // 0: nothing yet
var int SoldRank;             // a duel: which one
const LEAVES = 450.0;         // the buyer has gone away from the seller
var bool bFree;               // the buyer is not held while they talk
var bool bAsks;               // the bar is up and not answered
var int AskHealth;
var TimedCue LineCue;         // the end of the buyer's own line

function CoopExtShop Shop()
{
    if (Mgr == None || CoopExtMain(Mgr.Ext) == None)
        return None;
    return CoopExtMain(Mgr.Ext).Shop;
}

function DoEngageVendor(name nameSaveState)
{
    if (Shop() != None)
        Shop().Begin(self);
    bFree = Shop() != None && Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName();
    if (bFree)
        EngageFree(nameSaveState);
    else
        Super.DoEngageVendor(nameSaveState);
}

// What the game does, without taking the player and the camera.
function EngageFree(name nameSaveState)
{
    local harry h;

    h = harry(Level.PlayerHarryActor);
    nameVendorSavedState = nameSaveState;
    LoadBar(Vendor.GetSellingPrice());
    HPHud(h.myHUD).RegisterVendorManager(self);
    h.StartVendorEngagement(self);
    h.bKeepStationary = false;
    h.managerStatus.GetStatusGroup(class'StatusGroupJellybeans').SetEffectTypeToPermanent();
    Vendor.CutNotifyActor = self;
    Vendor.CutCommand(strCAPTURE_COMMAND);
    nItemsBoughtInCurrTransaction = 0;
    GotoState('FreeTalk');
}

// ... and its end. A scene may have taken the player meanwhile: that stays.
function DisengageFree()
{
    local harry h;

    h = harry(Level.PlayerHarryActor);
    GotoState('Idle');
    bFree = false;
    bAsks = false;
    if (LineCue != None && !LineCue.bDeleteMe)
        LineCue.Destroy();
    LineCue = None;
    if (h.CurrVendorManager == self)
        h.EndVendorEngagement();
    h.managerStatus.GetStatusGroup(class'StatusGroupJellybeans').SetEffectTypeToNormal();
    if (!h.bIsCaptured)
        h.myHUD.SetSubtitleText("", 0.01);
    Vendor.CutCommand(strRELEASE_COMMAND);
    Vendor.CutNotifyActor = None;
    BackToWork(Vendor);
    if (WeasTwin != None)
        BackToWork(WeasTwin);
}

function BackToWork(Characters c)
{
    c.DesiredRotation = c.rSave;
    c.GotoState('VendorIdle');
}

// Every frame of a free one: the buyer went away, was hurt, or a scene has them.
// (What is paid is handed over first.)
function FreeCheck()
{
    local harry h;

    h = harry(Level.PlayerHarryActor);
    if (!bFree || IsInState('MakePurchase'))
        return;
    if (h.bIsCaptured || Mgr.bDowned || VSize(h.Location - Vendor.Location) > LEAVES || (bAsks && h.GetHealthCount() < AskHealth))
    {
        Mgr.LogMsg("shop: the buyer is gone, the sale ends");
        DoDisengageVendor();
    }
}

// The bar holds the buyer until it is answered.
function Hold(bool bOn)
{
    local harry h;

    h = harry(Level.PlayerHarryActor);
    bAsks = bOn;
    if (!bFree || h.CurrVendorManager != self)
        return;
    h.bKeepStationary = bOn;
    AskHealth = h.GetHealthCount();
    if (bOn)
    {
        h.Acceleration = vect(0,0,0);
        h.Velocity *= vect(0,0,1);
    }
}

function DoDisengageVendor()
{
    if (bFree)
        DisengageFree();
    else
        Super.DoDisengageVendor();
    if (Shop() != None)
        Shop().Finish(self);
}

function DoCutTalk(Actor actorTalk, string strDialogID, string strTalkAnimName, string strLoopAnimName, string strIndefiniteParam, string strCue)
{
    if (Shop() != None)
        Shop().Said(self, strDialogID);
    // (our own figure is not taken for its line)
    if (bFree && actorTalk == Level.PlayerHarryActor && strDialogID != "" && !Vendor.IsDuelVendor() && Shop() != None)
    {
        LineCue = Spawn(class'TimedCue');
        LineCue.CutNotifyActor = self;
        LineCue.SetupTimer(Shop().Speak(Vendor, Shop().LINE_HARRY, actorTalk) + 0.3, strCue);
        return;
    }
    Super.DoCutTalk(actorTalk, strDialogID, strTalkAnimName, strLoopAnimName, strIndefiniteParam, strCue);
}

function DoNarratorInstructions()
{
    // (a duel's come through DoCutTalk)
    if (Shop() != None && !Vendor.IsDuelVendor())
        Shop().Said(self, Vendor.GetVendorInstructionId());
    Super.DoNarratorInstructions();
}

// The bar for the partner's sale: its pictures, as DoEngageVendor loads them.
function LoadBar(int nPrice)
{
    local string s;

    nCurrPrice = nPrice;
    strYes = Localize("All", strID_YES, "HPMenu");
    strNo = Localize("All", strID_NO, "HPMenu");
    if (textureVendorBarLeft != None)
        return;
    textureVendorBarLeft = Texture(DynamicLoadObject(strVENDORBAR_LEFT, class'Texture'));
    textureVendorBarRight = Texture(DynamicLoadObject(strVENDORBAR_RIGHT, class'Texture'));
    textureVendorButtonNormal = Texture(DynamicLoadObject(strVENDORBAR_BUTTON_NORMAL, class'Texture'));
    textureVendorButtonOver = Texture(DynamicLoadObject(strVENDORBAR_BUTTON_OVER, class'Texture'));
    switch (Vendor.CharacterSells)
    {
        case Vendor.ESells.Sells_Nimbus2001:
            s = strVENDORITEM_NIMBUS;
            break;
        case Vendor.ESells.Sells_QArmor:
            s = strVENDORITEM_QARMOR;
            break;
        case Vendor.ESells.Sells_WBark:
            s = strVENDORITEM_WBARK;
            break;
        case Vendor.ESells.Sells_FMucus:
            s = strVENDORITEM_FMUCUS;
            break;
        case Vendor.ESells.Sells_BronzeCards:
            s = strVENDORITEM_BRONZECARD;
            break;
        case Vendor.ESells.Sells_SilverCards:
            s = strVENDORITEM_SILVERCARD;
            break;
        case Vendor.ESells.Sells_Duel:
            s = strVENDORITEM_WIZDUEL;
            break;
    }
    if (s != "")
        textureItemToSell = Texture(DynamicLoadObject(s, class'Texture'));
}

function DrawVendorBar(Canvas canvas)
{
    Super.DrawVendorBar(canvas);
    if (Shop() != None)
        Shop().DrawVotes(canvas, self);
}

// Where the names of who chose it are written: right of the bar, beside the button.
function VoteSpot(Canvas canvas, bool bYes, out float x, out float y)
{
    local float f;

    f = canvas.GetHudScaleFactor() * HScale;
    x = GetVendorBarX(canvas) + (fVENDORBAR_W + 6) * f;
    y = fVENDORBAR_NOBUTTON_Y;
    if (bYes)
        y = fVENDORBAR_YESBUTTON_Y;
    y = GetVendorBarY(canvas) * HScale + (y + fVENDORBAR_BUTTON_TEXT_Y) * f;
}

// The mouse in units of the bar, from its corner: the same spot on any screen.
function MouseSpot(out float x, out float y)
{
    local HPConsole c;
    local float f;

    if (VendorCanvas == None)
        return;
    c = HPConsole(Level.PlayerHarryActor.Player.Console);
    f = VendorCanvas.GetHudScaleFactor() * HScale;
    x = (c.MouseX * c.Root.GUIScale - GetVendorBarX(VendorCanvas)) / f;
    y = (c.MouseY * c.Root.HGUIScale - GetVendorBarY(VendorCanvas) * HScale) / f;
}

function DrawPeerMouse(Canvas canvas, float x, float y)
{
    local HPConsole c;
    local float f;
    local Texture t;

    c = HPConsole(Level.PlayerHarryActor.Player.Console);
    t = c.Root.NormalCursor.Tex;
    if (t == None)
        return;
    f = canvas.GetHudScaleFactor() * HScale;
    x = GetVendorBarX(canvas) + x * f;
    y = GetVendorBarY(canvas) * HScale + y * f;
    if (x < 0 || y < 0 || x >= canvas.SizeX || y >= canvas.SizeY)
        return;
    canvas.DrawColor.R = 255;
    canvas.DrawColor.G = 200;
    canvas.DrawColor.B = 60;
    canvas.Style = 2;
    canvas.SetPos(x - c.Root.NormalCursor.HotX, y - c.Root.NormalCursor.HotY);
    canvas.DrawIcon(t, 1.0);
    canvas.Style = 1;
}

// The button under the pressed mouse: 1 yes, 2 no, 0 none.
function int Clicked()
{
    if (harry(Level.PlayerHarryActor).bVendorReply != 1 || VendorCanvas == None)
        return 0;
    if (IsMouseOverVendorYes())
        return 1;
    if (IsMouseOverVendorNo())
        return 2;
    return 0;
}

function ClickSound(bool bYes)
{
    if (bYes)
        Level.PlayerHarryActor.PlaySound(Sound'ss_gui_rotatebut_0003');
    else
        Level.PlayerHarryActor.PlaySound(Sound'ss_gui_rotatebut_0002');
}

// The talk before the bar, with nobody held.
state FreeTalk extends EngageVendor
{
    function CutCue(string cue)
    {
        if (cue ~= strCUE_VENDOR_TURN_DONE)
            cue = strCUE_CAMERA_IN_POSITION;
        Super.CutCue(cue);
    }

begin:
    if (WeasTwin != None)
    {
        WeasTwin.GotoState('stateIdle');
        WeasTwin.CutCommand(strFACE_HARRY_COMMAND);
    }
    Vendor.CutCommand(strFACE_HARRY_COMMAND, strCUE_VENDOR_TURN_DONE);
}

state VendorTransaction
{
    function RenderHud(Canvas canvas, bool bMenuMode, bool bFullCutMode, bool bHalfCutMode)
    {
        if (bAsks || !bFree)
            Super.RenderHud(canvas, bMenuMode, bFullCutMode, bHalfCutMode);
    }

    event EndState()
    {
        Super.EndState();
        Hold(false);
    }

    event BeginState()
    {
        Super.BeginState();
        Hold(true);
        if (Shop() != None)
            Shop().Offer(self);
    }

    event PlayerInput(float fDeltaTime)
    {
        local int k;

        if (!HPConsole(Level.PlayerHarryActor.Player.Console).Viewport.bShowWindowsMouse)
            return;
        k = Clicked();
        if (k == 0)
            return;
        if (Shop() != None)
            Shop().Picked(self, k);
        else
        {
            ClickSound(k == 1);
            Decide(k == 1);
        }
    }
}

state MakePurchase
{
    event BeginState()
    {
        Super.BeginState();
        SoldAt = Level.TimeSeconds;
        if (Vendor.IsDuelVendor())
            SoldRank = Vendor.DuelRank;
        if (Shop() != None)
            Shop().Sold(self);
    }
}

// What lies beside the seller now has just been bought.
function bool JustSold()
{
    return SoldAt != 0 && Level.TimeSeconds - SoldAt < SOLD_TIME;
}

// The offer is answered: what the game does after a click.
function Decide(bool bYes)
{
    if (!IsInState('VendorTransaction'))
        return;
    SetConsoleVendorBarFlags(false);
    Hold(false);
    if (bYes)
    {
        if (!Vendor.HaveSomethingToSell())
            DoCutTalk(Vendor, Vendor.GetVendorOutOfStockId(), GetAnimParam(), "", "", strCUE_OUT_OF_STOCK);
        else if (!HarryHasEnoughBeans(nCurrPrice))
            GotoState('NotEnoughBeans');
        else
        {
            nItemsBoughtInCurrTransaction++;
            GotoState('MakePurchase');
        }
    }
    else if (nItemsBoughtInCurrTransaction > 0)
        DoCutTalk(Vendor, Vendor.GetVendorTransactionDoneId(), GetAnimParam(), "", "", strCUE_TRANSACTION_DONE);
    else
        DoCutTalk(Vendor, Vendor.GetVendorDeclineId(), GetAnimParam(), "", "", strCUE_DECLINE_SALE);
}
