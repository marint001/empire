#include "unit_data.h"

#include <godot_cpp/core/class_db.hpp>

#include <string>
#include <unordered_map>

using namespace godot;

namespace empire {

static std::unordered_map<std::string, int> kind_codes;

int UnitData::kind_number(const String &name) {
	return kind_codes.try_emplace(name.utf8().get_data(), (int)kind_codes.size()).first->second;
}

int UnitData::kind_count() { return (int)kind_codes.size(); }

void UnitData::set_kind(const String &p_value) {
	kind = p_value;
	kind_code = kind_number(p_value);
	is_fort = p_value == "fort";
	is_balloon = p_value == "balloon";
}

void UnitData::set_domain(const String &p_value) {
	domain = p_value;
	is_air = p_value == "air";
	is_sea = p_value == "sea";
}

void UnitData::set_line(const String &p_value) {
	static const char *NAMES[] = { "tank", "infantry", "cavalry", "artillery", "fighter", "bomber", "recon", "airdef" };
	line = p_value;
	line_code = OTHER;
	for (int i = 0; i < OTHER; i++) {
		if (p_value == NAMES[i]) {
			line_code = (Line)i;
		}
	}
}

void UnitData::set_mission(const String &p_value) {
	mission = p_value;
	mission_code = p_value == "patrol" ? PATROL : p_value == "strike" ? STRIKE : p_value == "intercept" ? INTERCEPT : p_value == "ferry" ? FERRY : NO_MISSION;
}

// (Kept as plain C++ text: Godot's own is gone before these lists are.)
static std::vector<std::string> picture_names;
static std::unordered_map<std::string, int> picture_codes;

int UnitData::picture_number(const String &name) {
	const auto [place, is_new] = picture_codes.try_emplace(name.utf8().get_data(), (int)picture_names.size());
	if (is_new) {
		picture_names.push_back(place->first);
	}
	return place->second;
}

void UnitData::set_picture(const String &p_value) {
	picture = p_value;
	picture_code = picture_number(p_value);
}

String UnitData::picture_name(int code) { return String::utf8(picture_names[code].c_str()); }

int UnitData::picture_count() { return (int)picture_names.size(); }

void UnitData::face(int64_t way, double now) {
	if (way != facing && now - faced_at > 36.0) {
		facing = way;
		faced_at = now;
	}
}

void UnitData::set_route(const PackedVector2Array &points, const PackedByteArray &sea, const PackedFloat32Array &speeds) {
	path = points;
	path_sea = sea;
	path_speed = speeds;
}

void UnitData::next_point() {
	path.remove_at(0);
	path_sea.remove_at(0);
	path_speed.remove_at(0);
}

void UnitData::_bind_methods() {
#define PROPERTY(m_info, m_name) \
	ClassDB::bind_method(D_METHOD("get_" #m_name), &UnitData::get_##m_name); \
	ClassDB::bind_method(D_METHOD("set_" #m_name, "value"), &UnitData::set_##m_name); \
	ADD_PROPERTY(m_info, "set_" #m_name, "get_" #m_name);
#define FIELD(m_type, m_variant, m_name, m_default) PROPERTY(PropertyInfo(Variant::m_variant, #m_name), m_name)
	UNIT_FIELDS(FIELD)
#undef FIELD
	PROPERTY(PropertyInfo(Variant::STRING, "kind"), kind)
	PROPERTY(PropertyInfo(Variant::STRING, "domain"), domain)
	PROPERTY(PropertyInfo(Variant::STRING, "line"), line)
	PROPERTY(PropertyInfo(Variant::STRING, "picture"), picture)
	PROPERTY(PropertyInfo(Variant::STRING, "mission"), mission)
	PROPERTY(PropertyInfo(Variant::OBJECT, "target", PROPERTY_HINT_RESOURCE_TYPE, "UnitData", PROPERTY_USAGE_DEFAULT, "UnitData"), target)
	PROPERTY(PropertyInfo(Variant::OBJECT, "firing_at", PROPERTY_HINT_RESOURCE_TYPE, "UnitData", PROPERTY_USAGE_DEFAULT, "UnitData"), firing_at)
	PROPERTY(PropertyInfo(Variant::OBJECT, "helping", PROPERTY_HINT_RESOURCE_TYPE, "UnitData", PROPERTY_USAGE_DEFAULT, "UnitData"), helping)
#undef PROPERTY
	ClassDB::bind_method(D_METHOD("fights"), &UnitData::fights);
	ClassDB::bind_method(D_METHOD("is_moving"), &UnitData::is_moving);
	ClassDB::bind_method(D_METHOD("at_sea"), &UnitData::at_sea);
	ClassDB::bind_method(D_METHOD("face", "way", "now"), &UnitData::face);
	ClassDB::bind_method(D_METHOD("set_route", "points", "sea", "speeds"), &UnitData::set_route);
	ClassDB::bind_method(D_METHOD("next_point"), &UnitData::next_point);
}

} // namespace empire
