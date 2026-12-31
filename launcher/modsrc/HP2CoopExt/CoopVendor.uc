//================================================================================
// CoopVendor - the game's own sale (VendorManager) with ears for the shared
// shop: what is said, offered and sold here is told to CoopExtShop, and the
// answer to an offer comes from there. In the partner's game the same vendor's
// one draws the bar and knows where its buttons are.
//================================================================================

class CoopVendor extends VendorManager;

const SOLD_TIME = 15.0;

var CoopManager Mgr;
var float SoldAt;             // 0: nothing yet
var int SoldRank;             // a duel: which one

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
    Super.DoEngageVendor(nameSaveState);
}

function DoDisengageVendor()
{
    Super.DoDisengageVendor();
    if (Shop() != None)
        Shop().Finish(self);
}

function DoCutTalk(Actor actorTalk, string strDialogID, string strTalkAnimName, string strLoopAnimName, string strIndefiniteParam, string strCue)
{
    if (Shop() != None)
        Shop().Said(self, strDialogID);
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

state VendorTransaction
{
    event BeginState()
    {
        Super.BeginState();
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
