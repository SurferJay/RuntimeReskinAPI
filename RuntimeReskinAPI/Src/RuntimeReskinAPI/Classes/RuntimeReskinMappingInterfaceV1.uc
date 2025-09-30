// RuntimeReskinMappingInterfaceV1.uc
interface RuntimeReskinMappingInterfaceV1;

// INTERFACE STABILITY: Do not change this signature after release — mismatches cause CTDs in dependent mods.
// To evolve, leave this as v1 and create a new interface (v2, v3, …). Update registry code to check newer
// versions first, then fall back to older ones.

// Return true and fill OutArcPath when you have a mapping.
function bool ResolveMapping(name context, name templateName, XComGameState_Unit unitState, out string outArcPath);

/*********************************************************************************
 How do you use this? Read this section.
 Return true and put the archetype path you want to use for the passed-in unit in the outArcPath

 EXAMPLE: This is what your class would look like
 ------------- Your Mapping Provider --------------
// AASJ_RRA_MappingProvider.uc
class AASJ_RRA_MappingProvider extends Object implements(RuntimeReskinAPI.RuntimeReskinMappingInterfaceV1) dependson(X2DLCInfo_AdventAngels);

// Resolve an archetype path for a given unit template. (Your function signature MUST match the interface's perfectly)
function bool ResolveMapping(name context, name templateName, XComGameState_Unit unitState, out string outArcPath) {
    OutArcPath = something; //the archetype path that you want your rule to use if it wins
	return true;            //whether or not you want the archetype swap to be attempted
}

 ------------- Your X2DLCInfo Class --------------
// X2DLCInfo_AdventAngels.uc
class X2DLCInfo_AdventAngels extends X2DownloadableContentInfo;

static event OnPostTemplatesCreated() {
	// Register with RuntimeReskinAPI (Define IsModActive in your utils. It lets you avoid a hard dependency by gating the following call.)
	if (class'Utils'.static.IsModActive('RuntimeReskinAPI')) {
		class'RuntimeReskinRegistry'.static.RegisterMappingProviderClass(class'AASJ_RRA_MappingProvider');
		class'RuntimeReskinRegistry'.static.RegisterRulesProviderClass  (class'AASJ_RRA_RulesProvider');
	}
{

*********************************************************************************/