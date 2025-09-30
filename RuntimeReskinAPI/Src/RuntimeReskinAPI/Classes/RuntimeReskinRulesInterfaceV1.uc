// RuntimeReskinRulesInterfaceV1.uc
interface RuntimeReskinRulesInterfaceV1;

// INTERFACE STABILITY: Do not change this signature after release — mismatches cause CTDs in dependent mods.
// To evolve, leave this as v1 and create a new interface (v2, v3, …). Update registry code to check newer
// versions first, then fall back to older ones.

// Return true if you want to reskin this unit. Set OutPriority (0 => default).
function bool ShouldReskin(name context, name templateName, XComGameState_Unit unitState, XComGameState gameState, out int outPriority);

/*********************************************************************************
 How do you use this? Read this section.
 When you want to reskin the passed-in unit, return true along with your outPriority.

 EXAMPLE: This is what your class would look like
 ------------- Your Rules Provider --------------
 // AASJ_RRA_RulesProvider.uc
 class AASJ_RRA_RulesProvider extends Object implements(RuntimeReskinAPI.RuntimeReskinRulesInterfaceV1);

// Decide "Should this unit be reskinned at all?" (Your function signature MUST match the interface's perfectly)
function bool ShouldReskin(name context, name templateName, XComGameState_Unit unitState, XComGameState gameState, out int outPriority) {
	outPriority = 50; //assign your desired priority. Don't be an elephant, though.
	return true;      //return your result. true=reskin, 0=ignore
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