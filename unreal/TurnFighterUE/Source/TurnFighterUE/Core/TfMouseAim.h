#pragma once
// Mouse steering: the mouse moves an aim point, and this flies the plane toward
// it by banking into the turn and holding the nose on the point. It only writes
// the stick and rudder, so the plane still obeys the full flight model.
// The Godot game has the same logic in scripts/mouse_aim.gd.

#include "TfFlight.h"

namespace Tf
{
class MouseAim
{
public:
	double AimHeading = 0.0; // degrees, 0 = north
	double AimPitch = 0.0;   // degrees above the horizon

	/** Put the aim point straight ahead of the plane. */
	void Reset(const Flight& F);
	/** Right and Up in degrees. */
	void Move(double Right, double Up);
	/** Writes InPitch, InRoll and InYaw. Call once before each Flight::Tick. */
	void Fly(Flight& F, double Dt);
	Vec3 Direction() const;

private:
	double PitchHold = 0.0; // integral term: the stick position that holds the turn
};
} // namespace Tf
