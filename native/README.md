# Nampower exact-distance extension

`nampower-get-unit-distance.patch` applies to the official Nampower `v4.6.2`
tag. It exposes the hostile-unit positions Nampower already reads internally as:

```lua
local yards = GetUnitDistance("target")
```

The returned value is the three-dimensional center distance minus both units'
combat reach, clamped to zero. This matches ranged-combat distance more closely
than center-to-center coordinates.

Build requirements are Nampower's own: Visual Studio 2022 targeting Win32,
CMake, 32-bit Boost, and the Win32 hadesmem release. Do not place the DLL inside
the addon directory; replace the client-root `nampower.dll` only after backing up
the official DLL. Octo Launcher updates will overwrite a custom build.

