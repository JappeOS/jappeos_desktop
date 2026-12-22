#pragma once

#include <string>
#include <utility>

namespace JappeStudios::JappeOS::DesktopSettingsd
{
    // String trimming from: https://stackoverflow.com/questions/216823/how-can-i-trim-a-stdstring

    inline auto ws = " \t\n\r\f\v";

    // Trim from end of string (right)
    inline std::string rtrim(std::string s, const char* t = ws)
    {
        const auto pos = s.find_last_not_of(t);

        if (pos == std::string::npos)
            s.clear();
        else
            s.erase(pos + 1);

        return s;
    }

    // Trim from beginning of string (left)
    inline std::string ltrim(std::string s, const char* t = ws)
    {
        const auto pos = s.find_first_not_of(t);

        if (pos == std::string::npos)
            s.clear();
        else
            s.erase(0, pos);

        return s;
    }

    // Trim from both ends
    inline std::string trim(std::string s, const char* t = ws)
    {
        return ltrim(rtrim(std::move(s), t), t);
    }
}