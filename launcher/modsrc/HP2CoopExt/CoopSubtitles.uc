//================================================================================
// CoopSubtitles - the game's subtitles and their black borders. Who watches the
// partner play (CoopExtFlyWatch) has their own Harry held all the time; a
// spoken hint would then open the borders of a cutscene, hide the display and
// stay. While bHintsOnly it is shown as in the player's game: its own border,
// gone with the text. It takes the place of the game's own only
// while we watch.
//================================================================================

class CoopSubtitles extends CutSceneManager;

var bool bHintsOnly;
var CutSceneManager Own;      // the game's

function DrawBorder(Canvas Canvas)
{
    if (!bHintsOnly || bCommentMode)
    {
        Super.DrawBorder(Canvas);
        return;
    }
    Canvas.SetPos(0.0, Canvas.SizeY - fCurrBorderHeight);
    Canvas.DrawTile(textureBorder, Canvas.SizeX + 1, fCurrBorderHeight + 1, 0.0, 0.0, textureBorder.USize, textureBorder.VSize);
}

// Every frame while we watch, not in a cutscene.
function HintsOnly()
{
    bHintsOnly = true;
    if (bBothBordersActive)
    {
        bBothBordersActive = false;
        bPopupBorderActive = true;
    }
    if (strText == "" && bPopupBorderActive)
        EndCutScene();
}

// The one that shows the texts while we watch.
static function CoopSubtitles Show(HPHud h)
{
    local CoopSubtitles s;

    s = CoopSubtitles(h.managerCutScene);
    if (s != None)
        return s;
    foreach h.AllActors(class'CoopSubtitles', s)
        break;
    if (s == None)
        s = h.Spawn(class'CoopSubtitles');
    if (s == None)
        return None;
    s.Own = h.managerCutScene;
    s.bCommentMode = h.managerCutScene.bCommentMode;
    s.bShowFF = h.managerCutScene.bShowFF;
    h.managerCutScene = s;
    return s;
}

// The game's own again.
static function Hide(HPHud h)
{
    local CoopSubtitles s;

    if (h == None)
        return;
    s = CoopSubtitles(h.managerCutScene);
    if (s == None)
        return;
    s.bHintsOnly = false;
    if (s.Own == None)
        return;
    s.Own.bCommentMode = s.bCommentMode;
    s.Own.bShowFF = s.bShowFF;
    h.managerCutScene = s.Own;
    s.Own = None;
    s.strText = "";
    s.strCutCommentText = "";
    s.GotoState('Idle');
}
