#pragma once

#include <string>

namespace JappeStudios::JappeOS::DesktopSettingsd
{
    // String trimming from: https://stackoverflow.com/questions/216823/how-can-i-trim-a-stdstring

    inline auto ws = " \t\n\r\f\v";

    // trim from end of string (right)
    inline std::string& rtrim(std::string s, const char* t = ws)
    {
        s.erase(s.find_last_not_of(t) + 1);
        return s;
    }

    // trim from beginning of string (left)
    inline std::string& ltrim(std::string s, const char* t = ws)
    {
        s.erase(0, s.find_first_not_of(t));
        return s;
    }

    // trim from both ends of string (right then left)
    inline std::string& trim(const std::string &s, const char* t = ws)
    {
        return ltrim(rtrim(s, t), t);
    }
}