{
  Author: Raymond van Venetië and Merlijn Wajer
  Project: Simba (https://github.com/MerlijnWajer/Simba)
  License: GNU General Public License (https://www.gnu.org/licenses/gpl-3.0)

  Utils for lape objects which we use for management of imported classes.
}
unit simba.script_objectutil;

{$i simba.inc}

interface

uses
  Classes, SysUtils,
  xpr.Lape,
  lpcompiler, lptypes,
  simba.target,
  simba.target_asyncmovemouse,
  simba.image,
  simba.finder,
  simba.httpclient,
  simba.json,
  simba.resourcefile;

{
 Lape objects internally are just dynarray of byte.
 We declare these objects as such:
   object
     Instance: Pointer;
     DontManage: Boolean;
   end;
 As the instance pointer is the first field we can just double pointer to access
}

const
  LapeObjectSize = SizeOf(Pointer) + SizeOf(Boolean);
  LapeObjectDontManageOffset = SizeOf(Pointer);

type
  TLapeObject = array of Byte;
  PLapeObject = ^TLapeObject;

  PLapeObjectHTTPClient = ^PSimbaHTTPClient;
  PLapeObjectImage = ^PSimbaImage;
  PLapeObjectFinder = ^PSimbaFinder;
  PLapeObjectTarget = ^PSimbaTarget;
  PLapeObjectJSON = ^PSimbaJSONItem;
  PLapeObjectResourceWriter = ^PSimbaResourceWriter;
  PLapeObjectResourceReader = ^PSimbaResourceReader;
  PLapeObjectASyncMouse = ^PASyncMouse;

function IsLapeObjectManage(const Obj: PLapeObject): Boolean;
procedure SetLapeObjectManage(const Obj: PLapeObject; const Value: Boolean);

procedure LapeObjectImport(const Compiler: TLapeCompiler; const Name: lpString);
procedure LapeObjectDestroy(const Obj: PLapeObject);
function LapeObjectAlloc(Instance: Pointer; Manage: Boolean = True): TLapeObject;
// Obj^ := LapeObjectAlloc(Instance, False)
procedure LapeObjectAssign(const Obj: PLapeObject; Instance: Pointer);
// Obj := nil, for one that LapeObjectAlloc made and the script was lent
procedure LapeObjectRelease(var Obj: TLapeObject);

var
  // The compiler of the script while it runs with Express, else nil.
  // Express has classes of its own instead of a byte array, with the same two
  // fields and the refcount in the same place.
  ScriptExpress: TExpressCompiler = nil;

implementation

function IsLapeObjectManage(const Obj: PLapeObject): Boolean;
begin
  Result := not PBoolean(@Obj^[LapeObjectDontManageOffset])^;
end;

procedure SetLapeObjectManage(const Obj: PLapeObject; const Value: Boolean);
begin
  PBoolean(@Obj^[LapeObjectDontManageOffset])^ := not Value;
end;

procedure LapeObjectImport(const Compiler: TLapeCompiler; const Name: lpString);
begin
  Compiler.addGlobalType('object {%CODETOOLS OFF} Instance: Pointer; DontManage: Boolean; {%CODETOOLS ON} end;', Name);
end;

// just cast to TObject and call destructor
procedure LapeObjectDestroy(const Obj: PLapeObject);
type
  PObject = ^TObject;
  PPObject = ^PObject;
begin
  if IsLapeObjectManage(Obj) and Assigned(PPObject(Obj)^^) then
    FreeAndNil(PPObject(Obj)^^);
end;

// Should never really need to use this
function LapeObjectAlloc(Instance: Pointer; Manage: Boolean): TLapeObject;
begin
  Result := nil;
  if (ScriptExpress <> nil) then // a class without a destructor does for every type, as it is not managed
    Pointer(Result) := ScriptExpress.NewObject('_THostObject', Instance)
  else
    SetLength(Result, LapeObjectSize);

  PPointer(@Result[0])^ := Instance;
  if not Manage then
    PBoolean(@Result[LapeObjectDontManageOffset])^ := True;
end;

procedure LapeObjectAssign(const Obj: PLapeObject; Instance: Pointer);
type
  PObjectRefCount = ^SizeInt;
var
  RefCount: PObjectRefCount;
begin
  // The compiler here would free what Obj was as if it were an array. So with
  // Express it is written to, if no one else has it.
  if (ScriptExpress <> nil) and (PPointer(Obj)^ <> nil) then
  begin
    RefCount := PPointer(Obj)^ - 2 * SizeOf(SizeInt);
    if (RefCount^ = 1) then
    begin
      PPointer(PPointer(Obj)^)^ := Instance;
      SetLapeObjectManage(Obj, False);
      Exit;
    end;
    Dec(RefCount^);
    PPointer(Obj)^ := nil;
  end;

  Obj^ := LapeObjectAlloc(Instance, False);
end;

procedure LapeObjectRelease(var Obj: TLapeObject);
begin
  if (ScriptExpress <> nil) and (Pointer(Obj) <> nil) then
  begin
    // one more field before the fields than an array has
    if (InterlockedDecrement(PLongInt(Pointer(Obj) - 2 * SizeOf(SizeInt))^) = 0) then
      FreeMem(Pointer(Obj) - 3 * SizeOf(SizeInt));
    Pointer(Obj) := nil;
  end;

  Obj := nil;
end;

end.

