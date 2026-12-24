using System.IO;
using UnrealBuildTool;

public class TurnFighterUE : ModuleRules
{
	public TurnFighterUE(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
		PublicDependencyModuleNames.AddRange(new string[] {
			"Core", "CoreUObject", "Engine", "InputCore", "ProceduralMeshComponent", "RHI"
		});
		// Core/ is plain C++ with no Unreal headers; it is also tested outside the engine.
		PrivateIncludePaths.Add(ModuleDirectory);
		PrivateIncludePaths.Add(Path.Combine(ModuleDirectory, "Core"));
	}
}
