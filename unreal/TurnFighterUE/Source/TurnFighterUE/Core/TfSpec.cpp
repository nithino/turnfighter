#include "TfSpec.h"

#include <sstream>

namespace Tf
{
double PlaneSpec::Get(const char* Key, double Default) const
{
	const auto It = Num.find(Key);
	return It == Num.end() ? Default : It->second;
}

void PlaneSpec::Finish()
{
	bJet = EngineType == "jet";
	MassEmpty = Get("mass_empty");
	FuelMax = Get("fuel_max");
	FuelBurnFull = Get("fuel_burn_full");
	Inertia = {Get("inertia_x", 1), Get("inertia_y", 1), Get("inertia_z", 1)};
	PilotEye = {Get("pilot_eye_x"), Get("pilot_eye_y"), Get("pilot_eye_z")};
	WingArea = Get("wing_area");
	WingSpan = Get("wing_span");
	Oswald = Get("oswald", 0.8);
	Cl0 = Get("cl0");
	ClAlpha = Get("cl_alpha");
	StallDeg = Get("stall_deg");
	StallNegDeg = Get("stall_neg_deg");
	Cd0 = Get("cd0");
	CdGear = Get("cd_gear");
	CdFlaps = Get("cd_flaps");
	ClFlaps = Get("cl_flaps");
	CdWave = Get("cd_wave");
	MachCrit = Get("mach_crit", 0.85);
	Power = Get("power");
	StaticThrust = Get("static_thrust");
	PropEfficiency = Get("prop_efficiency");
	IdlePower = Get("idle_power");
	RpmIdle = Get("rpm_idle");
	RpmMax = Get("rpm_max", 1);
	bHasEtaLow = Num.count("prop_eta_low") > 0;
	PropEtaLow = Get("prop_eta_low");
	PropVLow = Get("prop_v_low");
	PropVHigh = Get("prop_v_high");
	bHasCritAlt = Num.count("crit_alt_m") > 0;
	CritAlt = Get("crit_alt_m");
	ThrustDry = Get("thrust_dry");
	ThrustAb = Get("thrust_ab");
	TsfcDry = Get("tsfc_dry");
	TsfcAb = Get("tsfc_ab");
	GLimit = Get("g_limit");
	TvcPower = Get("tvc_power");
	RefSpeed = Get("ref_speed", 1);
	RollPower = Get("roll_power");
	RollDamping = Get("roll_damping");
	PitchPower = Get("pitch_power");
	PitchStability = Get("pitch_stability");
	PitchDamping = Get("pitch_damping");
	YawPower = Get("yaw_power");
	YawStability = Get("yaw_stability");
	YawDamping = Get("yaw_damping");
	DihedralEffect = Get("dihedral_effect");
	SideForce = Get("side_force");
	TorqueYaw = Get("torque_yaw");
	PropWash = Get("prop_wash");
	Gyro = Get("gyro");
	SuspK = Get("suspension_k");
	SuspC = Get("suspension_c");
	SuspTravel = Get("suspension_travel", 0.2);
	MaxSteerDeg = Get("max_steer_deg");
	GearTime = Get("gear_time", 5);
	GroundPitchDeg = Get("ground_pitch_deg");
	AglOffset = Get("agl_offset");
	ClMax = Get("cl_max", Cl0 + ClAlpha * Rad(StallDeg));
	FlapMaxDeg = Get("flap_max_deg");
	NeverExceed = Get("never_exceed");
	bGearRetractable = Get("gear_retractable", 1) != 0;
	bHasCanopy = Get("has_canopy", 1) != 0;
	bHasHook = Get("has_hook", 0) != 0;
	if (FlapNotches.empty())
	{
		FlapNotches.push_back(0.0);
	}
}

double PlaneSpec::ApproachSpeed(double Mass) const
{
	const double FlapCl = FlapNotches.size() > 1 ? ClFlaps : 0.0;
	const double Cl = std::min((ClMax + FlapCl) / 1.69, Cl0 + ClAlpha * Rad(13.0) + FlapCl);
	return std::sqrt(2.0 * Mass * 9.81 / (1.225 * WingArea * Cl));
}

std::vector<PlaneSpec> ParsePlanes(const std::string& Text)
{
	std::vector<PlaneSpec> Out;
	std::istringstream In(Text);
	std::string Line;
	while (std::getline(In, Line))
	{
		if (!Line.empty() && Line.back() == '\r')
		{
			Line.pop_back();
		}
		if (Line.empty() || Line[0] == '#')
		{
			continue;
		}
		std::istringstream Ls(Line);
		std::string Kind;
		Ls >> Kind;
		if (Kind == "plane")
		{
			Out.emplace_back();
			Ls >> Out.back().Id;
			continue;
		}
		if (Out.empty())
		{
			continue;
		}
		PlaneSpec& P = Out.back();
		if (Kind == "s")
		{
			std::string Key, Value;
			Ls >> Key;
			std::getline(Ls >> std::ws, Value);
			if (Key == "name") P.Name = Value;
			else if (Key == "era") P.Era = Value;
			else if (Key == "country") P.Country = Value;
			else if (Key == "role") P.Role = Value;
			else if (Key == "description") P.Description = Value;
			else if (Key == "engine_type") P.EngineType = Value;
		}
		else if (Kind == "n")
		{
			std::string Key;
			double V = 0.0;
			Ls >> Key >> V;
			P.Num[Key] = V;
		}
		else if (Kind == "flap")
		{
			double V = 0.0;
			Ls >> V;
			P.FlapNotches.push_back(V);
		}
		else if (Kind == "wheel")
		{
			WheelSpec W;
			int Steer = 0, Brake = 0, Skid = 0;
			Ls >> W.Pos.x >> W.Pos.y >> W.Pos.z >> W.Radius >> Steer >> Brake >> Skid;
			W.bSteer = Steer != 0;
			W.bBrake = Brake != 0;
			W.bSkid = Skid != 0;
			P.Wheels.push_back(W);
		}
		else if (Kind == "crash")
		{
			Vec3 V;
			Ls >> V.x >> V.y >> V.z;
			P.CrashPoints.push_back(V);
		}
		else if (Kind == "end")
		{
			P.Finish();
		}
	}
	return Out;
}
} // namespace Tf
