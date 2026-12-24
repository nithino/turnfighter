#pragma once
// Terrain heights, trees and rings, read from Content/Data/world.txt and world.bin.

#include "TfMath.h"

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace Tf
{
struct Tree
{
	Vec3 Base;
	double Scale = 1.0;
};
struct Ring
{
	Vec3 Pos, Axis;
};

class Terrain
{
public:
	int Cells = 0;
	double Size = 0.0;
	double FieldElevation = 0.0, RunwayHalfWidth = 0.0, RunwayHalfLength = 0.0;
	std::vector<float> Heights; // (Cells + 1)^2, row by row along +x, rows along +z
	std::vector<Tree> Trees;
	std::vector<Ring> Rings;

	bool Load(const std::string& Text, const uint8_t* Bin, size_t BinSize);
	double Step() const { return Size / Cells; }
	float At(int Ix, int Iz) const { return Heights[static_cast<size_t>(Iz) * (Cells + 1) + Ix]; }
	/** Land height on the same triangles that are drawn. Sea floor outside the map. */
	double HeightAt(double X, double Z) const;
	/** Land or sea level, whichever is higher. */
	double SurfaceAt(double X, double Z) const { return std::max(HeightAt(X, Z), 0.0); }
	bool OnRunway(double X, double Z) const { return std::fabs(X) <= RunwayHalfWidth && std::fabs(Z) <= RunwayHalfLength; }
};
} // namespace Tf
