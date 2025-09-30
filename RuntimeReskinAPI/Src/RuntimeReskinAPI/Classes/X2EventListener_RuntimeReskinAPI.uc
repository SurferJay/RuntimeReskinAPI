// X2EventListener_RuntimeReskinAPI
class X2EventListener_RuntimeReskinAPI extends X2EventListener;

//------------------------------------------------------------------------------
// CreateTemplates: return the single listener template for this mod.
//------------------------------------------------------------------------------
static function array<X2DataTemplate> CreateTemplates() {
    local array<X2DataTemplate> templates;

    templates.AddItem(CreateTacticalListeners());

    return templates;
}

//------------------------------------------------------------------------------
// CreateTacticalListeners: minimal, reload-safe event set (spawn+reload & cinematic).
//------------------------------------------------------------------------------
static final function X2EventListenerTemplate CreateTacticalListeners() {
    local CHEventListenerTemplate listenerTemplate;

    // CHL-friendly explicit construction with a stable template name.
    listenerTemplate = new(None, string('RuntimeReskinAPI_TacticalListeners')) class'CHEventListenerTemplate';
    listenerTemplate.SetTemplateName('RuntimeReskinAPI_TacticalListeners');

    listenerTemplate.RegisterInStrategy = false;
    listenerTemplate.RegisterInTactical = true;

	// Events Needed for API
	listenerTemplate.AddCHEvent('OnUnitBeginPlay',                                EventHandlerRRA, ELD_OnVisualizationBlockCompleted); //Gameplay Units (Requires CHL. OSS needed FindOrCreateVisualizer, which CTD'd PsiZombies & Faceless reveals)
    listenerTemplate.AddCHEvent('OnCreateCinematicPawn',                          EventHandlerRRA, ELD_Immediate);                     //Reveal Units   (Immediate is fine, as cinema pawns don't use states)
	listenerTemplate.AddCHEvent('RuntimeReskinAPI_OnLoadedSavedGameToTactical',   EventHandlerRRA, ELD_Immediate);                     //Sweep Reskin   (Immediate is fine, units already exist & we make our own state)

    return listenerTemplate;
}

// Pass the events to RuntimeReskinAPI, who will determine the context and next steps
static final function EventListenerReturn EventHandlerRRA(Object eventData, Object eventSource, XComGameState gameState, name eventId, Object callbackData) {
    class'RuntimeReskinAPI'.static.ApplyFromEvent(eventData, eventSource, gameState, eventId);
	return ELR_NoInterrupt;
}