#pragma once
// Reader for the .tfm aircraft models exported by tools/unreal/export_unreal.gd,
// and the code that poses their moving parts.

#include "TfMath.h"

#include <cstddef>
#include <cstdint>
#include <vector>

namespace Tf
{
/** Same order as CHANNELS in export_unreal.gd. */
enum class Channel : uint32_t
{
	Gear, Flaps, Canopy, Hook, Aileron, Elevator, Rudder, Steer, Throttle, Sweep, Comp0, Comp1, Comp2, Count
};

enum PartFlags : uint32_t
{
	PartProp = 1,
	PartWheel0 = 2,
	PartWheel1 = 4,
	PartWheel2 = 8,
	PartHead = 16,
	PartFlame = 32,
};

enum class MatKind : uint32_t
{
	Plain, Paint, Glass, Glow
};

struct ModelMaterial
{
	float R = 0, G = 0, B = 0, A = 1, Roughness = 1, Metallic = 0, Emission = 0; // colour is sRGB
	MatKind Kind = MatKind::Plain;
};

struct ModelSection
{
	uint32_t Material = 0;
	std::vector<Vec3> Pos, Normal;
	std::vector<uint32_t> Index; // clockwise seen from outside, Godot axes
};

struct ModelTrack
{
	Channel Ch = Channel::Gear;
	std::vector<double> Keys;
	std::vector<Xform> Values;
};

struct ModelPart
{
	int Parent = -1;
	uint32_t Flags = 0;
	Xform Pre, Base;
	std::vector<ModelTrack> Tracks;
	std::vector<ModelSection> Sections;
};

struct ModelPose
{
	double Value[static_cast<size_t>(Channel::Count)] = {1.0}; // gear down, the rest zero
	double PropAngle = 0.0, WheelAngle[3] = {0, 0, 0}, Flame = 0.0;
	double& operator[](Channel C) { return Value[static_cast<size_t>(C)]; }
	double operator[](Channel C) const { return Value[static_cast<size_t>(C)]; }
};

struct Model
{
	std::vector<ModelMaterial> Materials;
	std::vector<ModelPart> Parts;

	bool Load(const uint8_t* Data, size_t Size);
	/** Transform of every part relative to the aircraft. */
	void Evaluate(const ModelPose& Pose, std::vector<Xform>& Out) const;
	size_t TriangleCount() const;
};
} // namespace Tf
