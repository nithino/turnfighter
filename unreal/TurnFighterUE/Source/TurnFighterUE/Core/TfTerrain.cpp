#include "TfTerrain.h"

#include <cstring>
#include <sstream>

namespace Tf
{
bool Terrain::Load(const std::string& Text, const uint8_t* Bin, size_t BinSize)
{
	std::istringstream In(Text);
	std::string Line;
	while (std::getline(In, Line))
	{
		std::istringstream Ls(Line);
		std::string Kind;
		Ls >> Kind;
		if (Kind == "terrain")
		{
			Ls >> Cells >> Size;
		}
		else if (Kind == "field")
		{
			Ls >> FieldElevation >> RunwayHalfWidth >> RunwayHalfLength;
		}
		else if (Kind == "ring")
		{
			Ring R;
			Ls >> R.Pos.x >> R.Pos.y >> R.Pos.z >> R.Axis.x >> R.Axis.y >> R.Axis.z;
			R.Axis = R.Axis.Normalized();
			Rings.push_back(R);
		}
	}
	if (Cells < 1 || Cells > 8192 || Size <= 0.0)
	{
		return false;
	}
	const size_t Count = static_cast<size_t>(Cells + 1) * (Cells + 1);
	if (BinSize < Count * 4 + 4)
	{
		return false;
	}
	Heights.resize(Count);
	std::memcpy(Heights.data(), Bin, Count * 4);
	uint32_t TreeCount = 0;
	std::memcpy(&TreeCount, Bin + Count * 4, 4);
	if (BinSize < Count * 4 + 4 + static_cast<size_t>(TreeCount) * 16)
	{
		return false;
	}
	Trees.resize(TreeCount);
	const uint8_t* P = Bin + Count * 4 + 4;
	for (Tree& T : Trees)
	{
		float V[4];
		std::memcpy(V, P, 16);
		P += 16;
		T.Base = {V[0], V[1], V[2]};
		T.Scale = V[3];
	}
	return true;
}

double Terrain::HeightAt(double X, double Z) const
{
	const double Fx = (X + Size * 0.5) / Step();
	const double Fz = (Z + Size * 0.5) / Step();
	if (!(Fx >= 0.0 && Fz >= 0.0 && Fx < Cells && Fz < Cells))
	{
		return -40.0;
	}
	const int Ix = static_cast<int>(Fx), Iz = static_cast<int>(Fz);
	const double U = Fx - Ix, V = Fz - Iz;
	const double H10 = At(Ix + 1, Iz), H01 = At(Ix, Iz + 1);
	if (U + V <= 1.0)
	{
		const double H00 = At(Ix, Iz);
		return H00 + (H10 - H00) * U + (H01 - H00) * V;
	}
	const double H11 = At(Ix + 1, Iz + 1);
	return H11 + (H01 - H11) * (1.0 - U) + (H10 - H11) * (1.0 - V);
}
} // namespace Tf
