#pragma once

#include "CoreMinimal.h"
#include "Subsystems/GameInstanceSubsystem.h"

#include "TfModel.h"
#include "TfSpec.h"
#include "TfTerrain.h"

#include "TFData.generated.h"

class UMaterialInstanceDynamic;
class UMaterialInterface;

/** The files in Content/Data, loaded once, plus the materials every actor shares. */
UCLASS()
class UTFData : public UGameInstanceSubsystem
{
	GENERATED_BODY()

public:
	virtual void Initialize(FSubsystemCollectionBase& Collection) override;

	std::vector<Tf::PlaneSpec> Planes;
	Tf::Terrain Terrain;
	bool bReady = false;

	bool LoadModel(const FString& File, Tf::Model& Out) const;
	int32 FindPlane(const char* Id) const;

	/** A material for one row of a .tfm file. Null when it should not be drawn. */
	UMaterialInterface* MakeMaterial(const Tf::ModelMaterial& M);
	/** One of the materials made by tf_materials.py, or Unreal's basic shape material if it is missing. */
	UMaterialInterface* GetBase(const TCHAR* Name);
	UMaterialInterface* MakePlain(const FLinearColor& Color, float Roughness);

private:
	UPROPERTY()
	TMap<FString, TObjectPtr<UMaterialInterface>> Bases;

	UPROPERTY()
	TArray<TObjectPtr<UMaterialInstanceDynamic>> Instances;
};

/** Godot axes (x right, y up, -z forward, metres) to Unreal axes (X forward, Y right, Z up, centimetres). */
inline FVector TfDir(const Tf::Vec3& V) { return FVector(-V.z, V.x, V.y); }
inline FVector TfPos(const Tf::Vec3& V) { return FVector(-V.z, V.x, V.y) * 100.0; }
FTransform TfTransform(const Tf::Xform& T);

class UProceduralMeshComponent;
/**
 * Adds one part's sections to a mesh component. ToAircraft is the part's place
 * in the aircraft at rest: paint patterns are drawn in those coordinates.
 */
void TfBuildSections(UProceduralMeshComponent* Mesh, const Tf::ModelPart& Part, const Tf::Xform& ToAircraft, const TArray<UMaterialInterface*>& Materials);
