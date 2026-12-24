#include "TFData.h"

#include "Materials/MaterialInstanceDynamic.h"
#include "Materials/MaterialInterface.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"
#include "ProceduralMeshComponent.h"

DEFINE_LOG_CATEGORY_STATIC(LogTurnFighter, Log, All);

namespace
{
std::string ReadText(const FString& File)
{
	TArray<uint8> Bytes;
	if (!FFileHelper::LoadFileToArray(Bytes, *(FPaths::ProjectContentDir() / TEXT("Data") / File)))
	{
		UE_LOG(LogTurnFighter, Error, TEXT("Missing Content/Data/%s"), *File);
		return std::string();
	}
	return std::string(reinterpret_cast<const char*>(Bytes.GetData()), static_cast<size_t>(Bytes.Num()));
}
} // namespace

void UTFData::Initialize(FSubsystemCollectionBase& Collection)
{
	Super::Initialize(Collection);
	Planes = Tf::ParsePlanes(ReadText(TEXT("planes.txt")));
	const std::string Bin = ReadText(TEXT("world.bin"));
	const bool bTerrain = Terrain.Load(ReadText(TEXT("world.txt")), reinterpret_cast<const uint8*>(Bin.data()), Bin.size());
	bReady = bTerrain && !Planes.empty();
	UE_LOG(LogTurnFighter, Display, TEXT("Loaded %d planes, terrain %s"), static_cast<int32>(Planes.size()), bTerrain ? TEXT("ok") : TEXT("FAILED"));
}

bool UTFData::LoadModel(const FString& File, Tf::Model& Out) const
{
	const std::string Raw = ReadText(File);
	const bool bOk = Out.Load(reinterpret_cast<const uint8*>(Raw.data()), Raw.size());
	if (!bOk)
	{
		UE_LOG(LogTurnFighter, Error, TEXT("Could not read model %s"), *File);
	}
	return bOk;
}

int32 UTFData::FindPlane(const char* Id) const
{
	for (size_t I = 0; I < Planes.size(); ++I)
	{
		if (Planes[I].Id == Id)
		{
			return static_cast<int32>(I);
		}
	}
	return 0;
}

UMaterialInterface* UTFData::GetBase(const TCHAR* Name)
{
	if (const TObjectPtr<UMaterialInterface>* Found = Bases.Find(Name))
	{
		return *Found;
	}
	UMaterialInterface* M = LoadObject<UMaterialInterface>(nullptr, *FString::Printf(TEXT("/Game/TurnFighter/Materials/%s.%s"), Name, Name));
	if (!M)
	{
		UE_LOG(LogTurnFighter, Warning, TEXT("Material %s is missing: run Content/Python/tf_materials.py in the editor"), Name);
		M = LoadObject<UMaterialInterface>(nullptr, TEXT("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"));
	}
	Bases.Add(Name, M);
	return M;
}

UMaterialInterface* UTFData::MakePlain(const FLinearColor& Color, float Roughness)
{
	UMaterialInstanceDynamic* D = UMaterialInstanceDynamic::Create(GetBase(TEXT("M_TF_Plain")), this);
	D->SetVectorParameterValue(TEXT("Color"), Color);
	D->SetScalarParameterValue(TEXT("Roughness"), Roughness);
	Instances.Add(D);
	return D;
}

UMaterialInterface* UTFData::MakeMaterial(const Tf::ModelMaterial& M)
{
	const TCHAR* Name = TEXT("M_TF_Plain");
	switch (M.Kind)
	{
	case Tf::MatKind::Paint: Name = TEXT("M_TF_Paint"); break;
	case Tf::MatKind::Glass: Name = TEXT("M_TF_Glass"); break;
	case Tf::MatKind::Glow: Name = TEXT("M_TF_Glow"); break;
	default: break;
	}
	UMaterialInstanceDynamic* D = UMaterialInstanceDynamic::Create(GetBase(Name), this);
	const auto Byte = [](float V) { return static_cast<uint8>(FMath::Clamp(FMath::RoundToInt(V * 255.0f), 0, 255)); };
	FLinearColor Color = FLinearColor::FromSRGBColor(FColor(Byte(M.R), Byte(M.G), Byte(M.B)));
	Color.A = M.A;
	D->SetVectorParameterValue(TEXT("Color"), Color);
	D->SetScalarParameterValue(TEXT("Opacity"), M.A);
	D->SetScalarParameterValue(TEXT("Roughness"), M.Roughness);
	D->SetScalarParameterValue(TEXT("Metallic"), M.Metallic);
	D->SetScalarParameterValue(TEXT("Emission"), M.Emission);
	Instances.Add(D);
	return D;
}

FTransform TfTransform(const Tf::Xform& T)
{
	return FTransform(FMatrix(TfDir(-T.b.z), TfDir(T.b.x), TfDir(T.b.y), TfPos(T.o)));
}

void TfBuildSections(UProceduralMeshComponent* Mesh, const Tf::ModelPart& Part, const Tf::Xform& ToAircraft, const TArray<UMaterialInterface*>& Materials)
{
	Tf::Mat3 NormalMatrix;
	if (!ToAircraft.b.Inverse(NormalMatrix))
	{
		NormalMatrix = Tf::Mat3();
	}
	NormalMatrix = NormalMatrix.Transposed();
	const auto Pack = [](double V) { return static_cast<uint8>(FMath::Clamp(FMath::RoundToInt((V * 0.5 + 0.5) * 255.0), 0, 255)); };

	int32 SectionIndex = 0;
	for (const Tf::ModelSection& S : Part.Sections)
	{
		TArray<FVector> Verts, Normals;
		TArray<FVector2D> UV0, UV1;
		TArray<FColor> Colors;
		TArray<int32> Tris;
		const int32 Num = static_cast<int32>(S.Pos.size());
		Verts.Reserve(Num);
		Normals.Reserve(Num);
		UV0.Reserve(Num);
		UV1.Reserve(Num);
		Colors.Reserve(Num);
		Tris.Reserve(static_cast<int32>(S.Index.size()));
		for (int32 I = 0; I < Num; ++I)
		{
			Verts.Add(TfPos(S.Pos[I]));
			Normals.Add(TfDir(S.Normal[I]));
			const Tf::Vec3 A = ToAircraft * S.Pos[I];
			const Tf::Vec3 N = (NormalMatrix * S.Normal[I]).Normalized();
			UV0.Add(FVector2D(A.x, A.y));
			UV1.Add(FVector2D(A.z, 0.0));
			Colors.Add(FColor(Pack(N.x), Pack(N.y), Pack(N.z)));
		}
		// The change of axes mirrors the model, so the triangle order is reversed to keep the outside facing out.
		for (size_t I = 0; I + 2 < S.Index.size(); I += 3)
		{
			Tris.Add(static_cast<int32>(S.Index[I]));
			Tris.Add(static_cast<int32>(S.Index[I + 2]));
			Tris.Add(static_cast<int32>(S.Index[I + 1]));
		}
		const TArray<FVector2D> NoUV;
		Mesh->CreateMeshSection(SectionIndex, Verts, Tris, Normals, UV0, UV1, NoUV, NoUV, Colors, TArray<FProcMeshTangent>(), false);
		Mesh->SetMaterial(SectionIndex, Materials[static_cast<int32>(S.Material)]);
		++SectionIndex;
	}
}
