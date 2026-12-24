#include "TFWorld.h"

#include "Components/DirectionalLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/HierarchicalInstancedStaticMeshComponent.h"
#include "Components/PostProcessComponent.h"
#include "Components/SkyAtmosphereComponent.h"
#include "Components/SkyLightComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/VolumetricCloudComponent.h"
#include "Engine/GameInstance.h"
#include "Engine/StaticMesh.h"
#include "ProceduralMeshComponent.h"
#include "TFData.h"
#include "UObject/ConstructorHelpers.h"

ATFWorld::ATFWorld()
{
	PrimaryActorTick.bCanEverTick = false;
	USceneComponent* Root = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	Root->SetMobility(EComponentMobility::Movable);
	SetRootComponent(Root);

	Sun = CreateDefaultSubobject<UDirectionalLightComponent>(TEXT("Sun"));
	Sun->SetupAttachment(Root);
	Sun->SetMobility(EComponentMobility::Movable);
	Sun->SetRelativeRotation(FRotator(-38.0, 35.0, 0.0));
	Sun->Intensity = 10.0f; // lux; matches the exposure range below
	Sun->LightSourceAngle = 0.54f;

	Atmosphere = CreateDefaultSubobject<USkyAtmosphereComponent>(TEXT("Atmosphere"));
	Atmosphere->SetupAttachment(Root);

	SkyLight = CreateDefaultSubobject<USkyLightComponent>(TEXT("SkyLight"));
	SkyLight->SetupAttachment(Root);
	SkyLight->SetMobility(EComponentMobility::Movable);
	SkyLight->bRealTimeCapture = true;

	Fog = CreateDefaultSubobject<UExponentialHeightFogComponent>(TEXT("Fog"));
	Fog->SetupAttachment(Root);

	Clouds = CreateDefaultSubobject<UVolumetricCloudComponent>(TEXT("Clouds"));
	Clouds->SetupAttachment(Root);

	Post = CreateDefaultSubobject<UPostProcessComponent>(TEXT("Post"));
	Post->SetupAttachment(Root);
	Post->bUnbound = true;

	static ConstructorHelpers::FObjectFinder<UStaticMesh> Cone(TEXT("/Engine/BasicShapes/Cone.Cone"));
	static ConstructorHelpers::FObjectFinder<UStaticMesh> Cylinder(TEXT("/Engine/BasicShapes/Cylinder.Cylinder"));
	static ConstructorHelpers::FObjectFinder<UStaticMesh> Plane(TEXT("/Engine/BasicShapes/Plane.Plane"));
	ConeMesh = Cone.Object;
	CylinderMesh = Cylinder.Object;
	PlaneMesh = Plane.Object;
}

void ATFWorld::BeginPlay()
{
	Super::BeginPlay();
	Sun->SetAtmosphereSunLight(true);
	Fog->SetFogDensity(0.004f);
	Fog->SetFogHeightFalloff(0.08f);
	// Keep the picture steady when the view swings between sea, sky and cockpit (EV100 units).
	Post->Settings.bOverride_AutoExposureMinBrightness = true;
	Post->Settings.AutoExposureMinBrightness = 1.0f;
	Post->Settings.bOverride_AutoExposureMaxBrightness = true;
	Post->Settings.AutoExposureMaxBrightness = 3.5f;
	Post->Settings.bOverride_MotionBlurAmount = true;
	Post->Settings.MotionBlurAmount = 0.0f;

	UTFData* Data = GetGameInstance()->GetSubsystem<UTFData>();
	if (Data && Data->bReady)
	{
		BuildTerrain(*Data);
		BuildAirfield(*Data);
		BuildSea(*Data);
		BuildTrees(*Data);
	}
}

void ATFWorld::BuildTerrain(UTFData& Data)
{
	const Tf::Terrain& T = Data.Terrain;
	UMaterialInterface* Material = Data.GetBase(TEXT("M_TF_Terrain"));
	const double Step = T.Step();
	const double Half = T.Size * 0.5;
	const int32 Chunk = 50; // cells per side, so far-off chunks can be skipped
	for (int32 Cz = 0; Cz < T.Cells; Cz += Chunk)
	{
		for (int32 Cx = 0; Cx < T.Cells; Cx += Chunk)
		{
			const int32 Nx = FMath::Min(Chunk, T.Cells - Cx);
			const int32 Nz = FMath::Min(Chunk, T.Cells - Cz);
			TArray<FVector> Verts, Normals;
			TArray<FVector2D> UV0;
			TArray<int32> Tris;
			for (int32 Iz = Cz; Iz <= Cz + Nz; ++Iz)
			{
				for (int32 Ix = Cx; Ix <= Cx + Nx; ++Ix)
				{
					const double X = Ix * Step - Half;
					const double Z = Iz * Step - Half;
					Verts.Add(TfPos({X, T.At(Ix, Iz), Z}));
					const double Dx = T.At(FMath::Min(Ix + 1, T.Cells), Iz) - T.At(FMath::Max(Ix - 1, 0), Iz);
					const double Dz = T.At(Ix, FMath::Min(Iz + 1, T.Cells)) - T.At(Ix, FMath::Max(Iz - 1, 0));
					Normals.Add(TfDir(Tf::Vec3(-Dx, 2.0 * Step, -Dz).Normalized()));
					UV0.Add(FVector2D(X, Z));
				}
			}
			const int32 Row = Nx + 1;
			for (int32 Iz = 0; Iz < Nz; ++Iz)
			{
				for (int32 Ix = 0; Ix < Nx; ++Ix)
				{
					const int32 P0 = Iz * Row + Ix;
					const int32 P1 = P0 + 1;
					const int32 P2 = P0 + Row;
					const int32 P3 = P2 + 1;
					Tris.Append({P0, P2, P1, P1, P2, P3});
				}
			}
			UProceduralMeshComponent* Mesh = NewObject<UProceduralMeshComponent>(this);
			Mesh->SetupAttachment(GetRootComponent());
			Mesh->RegisterComponent();
			Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
			Mesh->CreateMeshSection(0, Verts, Tris, Normals, UV0, TArray<FColor>(), TArray<FProcMeshTangent>(), false);
			Mesh->SetMaterial(0, Material);
		}
	}
}

void ATFWorld::BuildAirfield(UTFData& Data)
{
	Tf::Model Model;
	if (!Data.LoadModel(TEXT("world.tfm"), Model))
	{
		return;
	}
	TArray<UMaterialInterface*> Materials;
	for (const Tf::ModelMaterial& M : Model.Materials)
	{
		Materials.Add(Data.MakeMaterial(M));
	}
	UProceduralMeshComponent* Mesh = NewObject<UProceduralMeshComponent>(this);
	Mesh->SetupAttachment(GetRootComponent());
	Mesh->RegisterComponent();
	Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	TfBuildSections(Mesh, Model.Parts[0], Tf::Xform(), Materials);
}

void ATFWorld::BuildSea(UTFData& Data)
{
	UStaticMeshComponent* Sea = NewObject<UStaticMeshComponent>(this);
	Sea->SetupAttachment(GetRootComponent());
	Sea->SetStaticMesh(PlaneMesh);
	Sea->SetMaterial(0, Data.GetBase(TEXT("M_TF_Water")));
	Sea->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Sea->SetCastShadow(false);
	Sea->SetRelativeScale3D(FVector(1000.0 * 100.0, 1000.0 * 100.0, 1.0)); // the mesh is 1 m wide: 100 km of sea
	Sea->RegisterComponent();
}

UHierarchicalInstancedStaticMeshComponent* ATFWorld::AddInstances(UStaticMesh* Mesh, UMaterialInterface* Material)
{
	UHierarchicalInstancedStaticMeshComponent* C = NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
	C->SetupAttachment(GetRootComponent());
	C->SetStaticMesh(Mesh);
	C->SetMaterial(0, Material);
	C->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	C->SetCullDistances(500000, 600000); // fade out between 5 and 6 km
	C->RegisterComponent();
	return C;
}

void ATFWorld::BuildTrees(UTFData& Data)
{
	// Conifers: a trunk and three skirts of needles, each skirt smaller and higher.
	UMaterialInterface* Bark = Data.MakePlain(FLinearColor(0.06f, 0.035f, 0.02f), 0.95f);
	UMaterialInterface* Needles = Data.MakePlain(FLinearColor(0.012f, 0.045f, 0.014f), 0.9f);
	TArray<FTransform> Trunks, Skirts;
	FRandomStream Random(7);
	for (const Tf::Tree& T : Data.Terrain.Trees)
	{
		const FVector Base = TfPos(T.Base);
		const double S = T.Scale * Random.FRandRange(0.85f, 1.2f);
		const FQuat Turn(FVector::UpVector, Random.FRandRange(0.0f, 6.28f));
		// Engine cone and cylinder: 1 m wide, 1 m tall, origin in the middle.
		Trunks.Add(FTransform(Turn, Base + FVector(0, 0, 150.0 * S), FVector(0.45, 0.45, 4.0) * S));
		const double Width[3] = {5.0, 3.9, 2.6};
		const double Height[3] = {5.0, 4.6, 4.4};
		const double Centre[3] = {400.0, 680.0, 940.0};
		for (int32 K = 0; K < 3; ++K)
		{
			Skirts.Add(FTransform(Turn, Base + FVector(0, 0, Centre[K] * S), FVector(Width[K], Width[K], Height[K]) * S));
		}
	}
	AddInstances(CylinderMesh, Bark)->AddInstances(Trunks, false);
	AddInstances(ConeMesh, Needles)->AddInstances(Skirts, false);
}
