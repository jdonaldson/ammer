package ammer.patch;

import haxe.macro.Expr;

using ammer.FFITools;

class PatchLuaJIT {
  public static function patch(ctx:AmmerContext):Void {
    var pos = ctx.implType.pos;
    ctx.externIsExtern = false;

    // ammerNative holds the ffi.load() result (cdata namespace, not lua.Table)
    ctx.externFields.push({
      access: [AStatic],
      kind: FVar((macro:Dynamic), null),
      name: "ammerNative",
      pos: pos
    });

    // Build cdef string from FFI method signatures
    var cdefBuf = new StringBuf();
    for (method in ctx.ffiMethods) {
      // Error on unsupported features
      if (method.cPrereturn != null || method.cReturn != null) {
        haxe.macro.Context.fatalError(
          'LuaJIT FFI backend does not support @:ammer.c.prereturn or @:ammer.c.return (method: ${method.native})',
          method.field.pos
        );
      }
      cdefBuf.add(mapTypeC(method.ret, ""));
      cdefBuf.add(" ");
      cdefBuf.add(method.native);
      cdefBuf.add("(");
      var first = true;
      for (i in 0...method.args.length) {
        if (!first)
          cdefBuf.add(", ");
        first = false;
        cdefBuf.add(mapTypeC(method.args[i], 'arg_$i'));
      }
      if (first)
        cdefBuf.add("void");
      cdefBuf.add(");\n");
    }
    var cdefStr = cdefBuf.toString();
    var libName = ctx.libraryConfig.name;

    // Generate __init__ that calls ffi.cdef and ffi.load
    ctx.externFields.push({
      access: [AStatic],
      kind: FFun({
        args: [],
        expr: macro {
          untyped __lua__($v{'require("ffi").cdef([[\n${cdefStr}]])'});
          ammerNative = untyped __lua__($v{'require("ffi").load("${libName}")'});
          $b{[
            for (t in ([
              {ffi: Int, name: "int"},
              {ffi: String, name: "string"},
              {ffi: Bool, name: "bool"},
              {ffi: Float, name: "float"}
            ]:Array<{ffi:FFIType, name:String}>)) {
              if (!ctx.varCounter.exists(t.ffi))
                continue;
              // LuaJIT FFI can't access #define constants — emit error
              macro {
                $b{[ for (variable in ctx.ffiVariables) {
                  if (variable.type != t.ffi)
                    continue;
                  // For V1 we don't support constants via FFI, but we still set them to
                  // maintain API compat. Users should avoid #define constants with LuaJIT.
                  macro $p{ctx.implType.pack.concat([ctx.implType.name, variable.name])} = null;
                } ]};
              };
            }
          ]};
        },
        ret: (macro : Void)
      }),
      name: "__init__",
      pos: pos
    });
  }

  /**
    Maps FFIType to C type string for use in ffi.cdef declarations.
    Delegates to StubBaseC.mapTypeC for standard types.
  **/
  static function mapTypeC(t:FFIType, name:String):String {
    return (switch (t) {
      case SizeOfReturn: "size_t" + (name != "" ? ' $name' : "");
      case String: "const char *" + (name != "" ? ' $name' : "");
      case _: ammer.stub.StubBaseC.mapTypeC(t, name);
    });
  }
}

class PatchLuaJITMethod extends ammer.patch.PatchMethod {
  override public function visitArgument(i:Int, ffi:FFIType):Void {
    switch (ffi) {
      case SizeOfReturn:
        ctx.wrapExpr = macro {
          var _retSize = 0;
          ${ctx.wrapExpr};
        };
      case _:
    }
    super.visitArgument(i, ffi);
  }

  override public function finish():Void {
    var callArgs:Array<Expr> = [for (i in 0...externArgs.length) Utils.arg(i)];
    var nativeName = ctx.ffi.native;
    var retType = mapType(ctx.ffi.ret);

    ctx.top.externFields.push({
      access: [APublic, AStatic, AInline],
      name: ctx.ffi.uniqueName,
      kind: FFun({
        args: externArgs,
        expr: (switch (ctx.ffi.ret) {
          case String:
            macro return untyped __lua__($v{'require("ffi").string'})(ammerNative[$v{nativeName}]($a{callArgs}));
          case _:
            macro return untyped ammerNative[$v{nativeName}]($a{callArgs});
        }),
        ret: retType
      }),
      pos: ctx.ffi.field.pos
    });
  }

  public static function mapType(t:FFIType):ComplexType {
    return (switch (t) {
      case Bytes: (macro:String);
      case LibType(id, _): Ammer.typeMap[id].nativeType;
      case Derived(_, t) | NoSize(t) | SameSizeAs(t, _): mapType(t);
      case Closure(idx, args, ret, mode):
        TFunction(args.filter(a -> !a.match(ClosureDataUse)).map(mapType), mapType(ret));
      case _: t.toComplexType();
    });
  }
}
