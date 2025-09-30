// X2DLCInfo_RuntimeReskinAPI.uc
class X2DLCInfo_RuntimeReskinAPI extends X2DownloadableContentInfo;

// Run reskin sweep on loading a tactical save
static event OnLoadedSavedGameToTactical() {
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("RuntimeReskinAPI_OnLoadedSavedGameToTactical");
	`XEVENTMGR.TriggerEvent('RuntimeReskinAPI_OnLoadedSavedGameToTactical', none, none, NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

// Console command: RRASetLogMode 0|1
exec function RRASetLogMode(string Mode)
{
    local int NewMode;

    // Normalize and validate
    NewMode = int(Mode);
    if (NewMode != 0 && NewMode != 1) {
        class'RuntimeReskinAPI'.static.LogRRA("Console command: RRASetLogMode " $ Mode);
        return;
    }

    // Apply
    class'RuntimeReskinAPI'.default.RRA_LogMode = NewMode;

    // Optional: persist to INI; harmless if it doesn’t flush immediately
    class'RuntimeReskinAPI'.static.StaticSaveConfig();

    // Confirm
    class'RuntimeReskinAPI'.static.LogRRA("RRA[RRASetLogMode]: Log mode set to " $ string(NewMode));
}

// Console command: RRAShowRulesProviders
exec function RRAShowRulesProviders() {
	class'RuntimeReskinRegistry'.static.RRAShowRulesProviders();
}

// Console command: RRAShowMappingProviders
exec function RRAShowMappingProviders() {
	class'RuntimeReskinRegistry'.static.RRAShowMappingProviders();
}