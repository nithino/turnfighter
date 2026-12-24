#pragma once
// Small engine-free math types for the flight model and model loader.
// Axes follow the Godot game: x right, y up, -z forward, metres, right-handed.
// Nothing in Core/ includes Unreal headers, so it is also compiled and tested
// on its own (see unreal/tests).

#include <algorithm>
#include <cmath>

namespace Tf
{
constexpr double kPi = 3.14159265358979323846;

inline double Rad(double D) { return D * kPi / 180.0; }
inline double Deg(double R) { return R * 180.0 / kPi; }
inline double Clamp(double V, double Lo, double Hi) { return V < Lo ? Lo : (V > Hi ? Hi : V); }
inline double Lerp(double A, double B, double T) { return A + (B - A) * T; }
inline double SmoothStep(double A, double B, double X)
{
	const double T = Clamp((X - A) / (B - A), 0.0, 1.0);
	return T * T * (3.0 - 2.0 * T);
}
inline double MoveToward(double From, double To, double Step)
{
	return std::fabs(To - From) <= Step ? To : From + (To > From ? Step : -Step);
}
/** Wraps an angle in degrees to -180..180. */
inline double WrapDeg(double A)
{
	A = std::fmod(A + 180.0, 360.0);
	return (A < 0.0 ? A + 360.0 : A) - 180.0;
}

struct Vec3
{
	double x = 0.0, y = 0.0, z = 0.0;
	Vec3() = default;
	Vec3(double X, double Y, double Z) : x(X), y(Y), z(Z) {}
	Vec3 operator+(const Vec3& O) const { return {x + O.x, y + O.y, z + O.z}; }
	Vec3 operator-(const Vec3& O) const { return {x - O.x, y - O.y, z - O.z}; }
	Vec3 operator-() const { return {-x, -y, -z}; }
	Vec3 operator*(double S) const { return {x * S, y * S, z * S}; }
	Vec3 operator/(double S) const { return {x / S, y / S, z / S}; }
	Vec3& operator+=(const Vec3& O) { x += O.x; y += O.y; z += O.z; return *this; }
	double Dot(const Vec3& O) const { return x * O.x + y * O.y + z * O.z; }
	Vec3 Cross(const Vec3& O) const { return {y * O.z - z * O.y, z * O.x - x * O.z, x * O.y - y * O.x}; }
	double Length() const { return std::sqrt(Dot(*this)); }
	Vec3 Normalized() const
	{
		const double L = Length();
		return L > 0.0 ? *this / L : Vec3();
	}
};

/** 3x3 matrix stored as its three column vectors (the local axes). */
struct Mat3
{
	Vec3 x{1, 0, 0}, y{0, 1, 0}, z{0, 0, 1};
	Vec3 operator*(const Vec3& V) const { return x * V.x + y * V.y + z * V.z; }
	Mat3 operator*(const Mat3& O) const
	{
		Mat3 R;
		R.x = *this * O.x;
		R.y = *this * O.y;
		R.z = *this * O.z;
		return R;
	}
	Mat3 Transposed() const
	{
		Mat3 R;
		R.x = {x.x, y.x, z.x};
		R.y = {x.y, y.y, z.y};
		R.z = {x.z, y.z, z.z};
		return R;
	}
	double Determinant() const { return x.Dot(y.Cross(z)); }
	/** False when the matrix cannot be inverted (a part scaled to nothing). */
	bool Inverse(Mat3& Out) const
	{
		const double D = Determinant();
		if (std::fabs(D) < 1e-12)
		{
			return false;
		}
		Mat3 Rows;
		Rows.x = y.Cross(z) / D;
		Rows.y = z.Cross(x) / D;
		Rows.z = x.Cross(y) / D;
		Out = Rows.Transposed();
		return true;
	}
	Mat3 Orthonormalized() const
	{
		Mat3 R;
		R.x = x.Normalized();
		R.y = (y - R.x * R.x.Dot(y)).Normalized();
		R.z = (z - R.x * R.x.Dot(z) - R.y * R.y.Dot(z)).Normalized();
		return R;
	}
	static Mat3 AxisAngle(const Vec3& Axis, double A)
	{
		const double C = std::cos(A), S = std::sin(A), T = 1.0 - C;
		const Vec3& N = Axis;
		Mat3 R;
		R.x = {T * N.x * N.x + C, T * N.x * N.y + S * N.z, T * N.x * N.z - S * N.y};
		R.y = {T * N.x * N.y - S * N.z, T * N.y * N.y + C, T * N.y * N.z + S * N.x};
		R.z = {T * N.x * N.z + S * N.y, T * N.y * N.z - S * N.x, T * N.z * N.z + C};
		return R;
	}
};

struct Xform
{
	Mat3 b;
	Vec3 o;
	Vec3 operator*(const Vec3& V) const { return b * V + o; }
	Xform operator*(const Xform& O) const
	{
		Xform R;
		R.b = b * O.b;
		R.o = *this * O.o;
		return R;
	}
};
} // namespace Tf
