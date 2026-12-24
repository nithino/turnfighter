#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"

#include "TFWorld.generated.h"

class UDirectionalLightComponent;
class UExponentialHeightFogComponent;
class UHierarchicalInstancedStaticMeshComponent;
class UMaterialInterface;
class UPostProcessComponent;
class USkyAtmosphereComponent;
class USkyLightComponent;
class UStaticMesh;
class UTFData;
class UVolumetricCloudComponent;

/** Sun, sky, clouds, sea, island, airfield and trees, built from Content/Data. */
UCLASS()
class ATFWorld : public AActor
{
	GENERATED_BODY()

public:
	ATFWorld();

protected:
	virtual void BeginPlay() override;

private:
	void BuildTerrain(UTFData& Data);
	void BuildAirfield(UTFData& Data);
	void BuildSea(UTFData& Data);
	void BuildTrees(UTFData& Data);
	UHierarchicalInstancedStaticMeshComponent* AddInstances(UStaticMesh* Mesh, UMaterialInterface* Material);

	UPROPERTY()
	TObjectPtr<UDirectionalLightComponent> Sun;
	UPROPERTY()
	TObjectPtr<USkyAtmosphereComponent> Atmosphere;
	UPROPERTY()
	TObjectPtr<USkyLightComponent> SkyLight;
	UPROPERTY()
	TObjectPtr<UExponentialHeightFogComponent> Fog;
	UPROPERTY()
	TObjectPtr<UVolumetricCloudComponent> Clouds;
	UPROPERTY()
	TObjectPtr<UPostProcessComponent> Post;
	UPROPERTY()
	TObjectPtr<UStaticMesh> ConeMesh;
	UPROPERTY()
	TObjectPtr<UStaticMesh> CylinderMesh;
	UPROPERTY()
	TObjectPtr<UStaticMesh> PlaneMesh;
};
