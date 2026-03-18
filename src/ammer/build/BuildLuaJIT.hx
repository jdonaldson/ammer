package ammer.build;

import ammer.Config.AmmerLibraryConfig;

class BuildLuaJIT {
  public static function build(config:Config, libraries:Array<AmmerLibraryConfig>):Void {
    // No C stub compilation needed — LuaJIT FFI calls the native library directly.
    // Just copy the native library to the output directory if needed.
    if (config.lua.build != config.lua.output) {
      for (library in libraries) {
        var libFile = BuildTools.extensions('${library.name}.%DLL%');
        var src = '${config.lua.build}/$libFile';
        var dst = '${config.lua.output}/$libFile';
        if (sys.FileSystem.exists(src)) {
          sys.io.File.copy(src, dst);
        }
      }
    }
  }
}
