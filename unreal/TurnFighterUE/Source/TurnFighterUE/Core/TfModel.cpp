#include "TfModel.h"

#include <cstring>

namespace Tf
{
namespace
{
/** Bounds-checked little-endian reader. After any overrun every read returns zero. */
struct Reader
{
	const uint8_t* P;
	size_t Left;
	bool bOk = true;

	bool Take(void* Out, size_t N)
	{
		if (!bOk || N > Left)
		{
			bOk = false;
			std::memset(Out, 0, N);
			return false;
		}
		std::memcpy(Out, P, N);
		P += N;
		Left -= N;
		return true;
	}
	template <typename T>
	T Read()
	{
		T V;
		Take(&V, sizeof(T));
		return V;
	}
	/** A count that must still fit in the file, given a minimum size per item. */
	uint32_t Count(size_t MinBytes)
	{
		const uint32_t N = Read<uint32_t>();
		if (N > Left / MinBytes)
		{
			bOk = false;
			return 0;
		}
		return N;
	}
	Vec3 ReadVec()
	{
		const double X = Read<float>(), Y = Read<float>(), Z = Read<float>();
		return {X, Y, Z};
	}
	Xform ReadXform()
	{
		Xform T;
		T.b.x = ReadVec();
		T.b.y = ReadVec();
		T.b.z = ReadVec();
		T.o = ReadVec();
		return T;
	}
};

Vec3 LerpV(const Vec3& A, const Vec3& B, double T) { return A + (B - A) * T; }

Xform Sample(const ModelTrack& Tr, double V)
{
	size_t I = 0;
	while (I + 2 < Tr.Keys.size() && V > Tr.Keys[I + 1])
	{
		++I;
	}
	const double T = Clamp((V - Tr.Keys[I]) / (Tr.Keys[I + 1] - Tr.Keys[I]), 0.0, 1.0);
	const Xform &A = Tr.Values[I], &B = Tr.Values[I + 1];
	Xform R;
	R.b.x = LerpV(A.b.x, B.b.x, T);
	R.b.y = LerpV(A.b.y, B.b.y, T);
	R.b.z = LerpV(A.b.z, B.b.z, T);
	R.o = LerpV(A.o, B.o, T);
	return R;
}
} // namespace

bool Model::Load(const uint8_t* Data, size_t Size)
{
	Materials.clear();
	Parts.clear();
	Reader In{Data, Size};
	char Magic[4];
	In.Take(Magic, 4);
	if (std::memcmp(Magic, "TFM1", 4) != 0)
	{
		return false;
	}
	Materials.resize(In.Count(32));
	for (ModelMaterial& M : Materials)
	{
		M.R = In.Read<float>();
		M.G = In.Read<float>();
		M.B = In.Read<float>();
		M.A = In.Read<float>();
		M.Roughness = In.Read<float>();
		M.Metallic = In.Read<float>();
		M.Emission = In.Read<float>();
		const uint32_t Kind = In.Read<uint32_t>();
		M.Kind = Kind <= 3 ? static_cast<MatKind>(Kind) : MatKind::Plain;
	}
	Parts.resize(In.Count(112));
	for (size_t Pi = 0; Pi < Parts.size() && In.bOk; ++Pi)
	{
		ModelPart& P = Parts[Pi];
		P.Parent = In.Read<int32_t>();
		P.Flags = In.Read<uint32_t>();
		P.Pre = In.ReadXform();
		P.Base = In.ReadXform();
		if (P.Parent < -1 || P.Parent >= static_cast<int>(Pi))
		{
			return false; // parents always come first
		}
		P.Tracks.resize(In.Count(8));
		for (ModelTrack& T : P.Tracks)
		{
			const uint32_t Ch = In.Read<uint32_t>();
			const uint32_t Keys = In.Count(52);
			if (Ch >= static_cast<uint32_t>(Channel::Count) || Keys < 2)
			{
				return false;
			}
			T.Ch = static_cast<Channel>(Ch);
			for (uint32_t K = 0; K < Keys; ++K)
			{
				T.Keys.push_back(In.Read<float>());
				T.Values.push_back(In.ReadXform());
			}
		}
		P.Sections.resize(In.Count(36));
		for (ModelSection& S : P.Sections)
		{
			S.Material = In.Read<uint32_t>();
			const uint32_t Verts = In.Read<uint32_t>();
			const uint32_t Indices = In.Read<uint32_t>();
			const Vec3 Lo = In.ReadVec(), Ext = In.ReadVec();
			const size_t IndexSize = Verts > 65535 ? 4 : 2;
			if (!In.bOk || S.Material >= Materials.size() || In.Left / 9 < Verts || (In.Left - Verts * size_t(9)) / IndexSize < Indices)
			{
				return false;
			}
			S.Pos.reserve(Verts);
			S.Normal.reserve(Verts);
			for (uint32_t K = 0; K < Verts; ++K)
			{
				uint16_t Q[3];
				int8_t N[3];
				In.Take(Q, 6);
				In.Take(N, 3);
				S.Pos.push_back({Lo.x + Ext.x * Q[0] / 65535.0, Lo.y + Ext.y * Q[1] / 65535.0, Lo.z + Ext.z * Q[2] / 65535.0});
				S.Normal.push_back(Vec3(N[0], N[1], N[2]).Normalized());
			}
			S.Index.reserve(Indices);
			for (uint32_t K = 0; K < Indices; ++K)
			{
				const uint32_t V = IndexSize == 4 ? In.Read<uint32_t>() : In.Read<uint16_t>();
				if (V >= Verts)
				{
					return false;
				}
				S.Index.push_back(V);
			}
		}
	}
	return In.bOk && !Parts.empty();
}

void Model::Evaluate(const ModelPose& Pose, std::vector<Xform>& Out) const
{
	Out.resize(Parts.size());
	for (size_t I = 0; I < Parts.size(); ++I)
	{
		const ModelPart& P = Parts[I];
		Xform Local = P.Base;
		Mat3 BaseInv;
		const bool bInv = P.Base.b.Inverse(BaseInv);
		for (const ModelTrack& T : P.Tracks)
		{
			// Each channel adds its own move and turn relative to the base pose.
			const Xform K = Sample(T, Pose[T.Ch]);
			Local.o += K.o - P.Base.o;
			Local.b = bInv ? (K.b * BaseInv) * Local.b : K.b;
		}
		if (P.Flags & PartProp)
		{
			Local.b = Local.b * Mat3::AxisAngle({0, 0, 1}, Pose.PropAngle);
		}
		for (int W = 0; W < 3; ++W)
		{
			if (P.Flags & (PartWheel0 << W))
			{
				Local.b = Local.b * Mat3::AxisAngle({1, 0, 0}, -Pose.WheelAngle[W]);
			}
		}
		if (P.Flags & PartFlame)
		{
			Local.b.z = Local.b.z * std::max(Pose.Flame, 0.05);
		}
		const Xform Parent = P.Parent >= 0 ? Out[P.Parent] : Xform();
		Out[I] = Parent * P.Pre * Local;
	}
}

size_t Model::TriangleCount() const
{
	size_t N = 0;
	for (const ModelPart& P : Parts)
	{
		for (const ModelSection& S : P.Sections)
		{
			N += S.Index.size() / 3;
		}
	}
	return N;
}
} // namespace Tf
