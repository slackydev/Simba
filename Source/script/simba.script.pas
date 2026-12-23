{
  Author: Raymond van Venetië and Merlijn Wajer
  Project: Simba (https://github.com/MerlijnWajer/Simba)
  License: GNU General Public License (https://www.gnu.org/licenses/gpl-3.0)
}
unit simba.script;

{$i simba.inc}

interface

uses
  Classes, SysUtils,
  lptypes, lpvartypes, lpcompiler, lpparser, lpinterpreter, lpmessages,
  simba.base,
  simba.script_compiler,
  xpr.Lape,
  simba.script_communication,
  simba.script_plugin;

type
  TSimbaScript = class(TObject)
  protected
    FUserTerminated: Boolean;
    FTargetWindow: String;
    FHints: Boolean;
    FUseExpress: Boolean;
    FExpressRunning: Boolean;

    FScript: String;
    FScriptFileName: String;

    FCompiler: TScriptCompiler;
    FCodeRunner: TLapeCodeRunner;
    FCompileTime: Double;
    FRunningTime: Double;

    FPlugins: TSimbaScriptPluginList;
    FSimbaCommunication: TSimbaScriptCommunication;

    function DoCompilerPreprocessorFunc(Sender: TLapeCompiler; Name, Argument: lpString; out Value: lpString): Boolean;
    function DoCompilerMacro(Sender: TLapeCompiler; Name, Argument: lpString; out Value: lpString): Boolean;
    procedure DoCompilerHint(Sender: TLapeCompilerBase; Hint: lpString);
    procedure DoCompilerFindFile(Sender: TLapeCompiler; var FileName: lpString);
    function DoCompilerHandleDirective(Sender: TLapeCompiler; Directive, Argument: lpString; InPeek, InIgnore: Boolean): Boolean;
    function DoExpressPreprocessorFunc(Sender: TExpressCompiler; Name, Argument: String; out Value: String): Boolean;
    function DoExpressMacro(Sender: TExpressCompiler; Name, Argument: String; out Value: String): Boolean;
    procedure DoExpressHint(Sender: TObject; const Msg: String; const DocPos: TExpressDocPos);
    procedure DoExpressFindFile(Sender: TExpressCompiler; var FileName: String);
    function DoExpressHandleDirective(Sender: TExpressCompiler; Directive, Argument: String; InPeek, InIgnore: Boolean): Boolean;

    function PreprocessorFunc(CurrentFile, Name, Argument: String; out Value: String): Boolean;
    function Macro(CurrentFile, Name, Argument: String; out Value: String): Boolean;
    procedure FindFile(CurrentFile: String; var FileName: String);
    function HandleDirective(CurrentFile, Directive, Argument: String; Ignore: Boolean): Boolean;
    function GetState: ESimbaScriptState;

    procedure SetState(Value: ESimbaScriptState);
  public
    property CompileTime: Double read FCompileTime;
    property RunningTime: Double read FRunningTime;

    property Compiler: TScriptCompiler read FCompiler;

    property SimbaCommunication: TSimbaScriptCommunication read FSimbaCommunication;

    property TargetWindow: String read FTargetWindow write FTargetWindow;
    property Hints: Boolean write FHints;
    // Compile and run with Express, not Lape
    property UseExpress: Boolean read FUseExpress write FUseExpress;

    function Compile: Boolean;
    function Run: Boolean;
    procedure Dump(FileName: String);

    property State: ESimbaScriptState read GetState write SetState;
    property Script: String read FScript write FScript;
    property ScriptFileName: String read FScriptFileName write FScriptFileName;

    constructor Create; overload;
    constructor Create(Communication: TSimbaScriptCommunication); overload;
    constructor Create(FileName: String; Communication: TSimbaScriptCommunication = nil); overload;
    destructor Destroy; override;
  end;

implementation

uses
  simba.env, simba.fs, simba.datetime,
  simba.target,
  simba.vartype_string,
  simba.script_pluginloader,
  simba.script_imports;

function TSimbaScript.DoCompilerPreprocessorFunc(Sender: TLapeCompiler; Name, Argument: lpString; out Value: lpString): Boolean;
begin
  Result := PreprocessorFunc(Sender.Tokenizer.FileName, Name, Argument, Value);
end;

function TSimbaScript.DoExpressPreprocessorFunc(Sender: TExpressCompiler; Name, Argument: String; out Value: String): Boolean;
begin
  Result := PreprocessorFunc(Sender.Tokenizer.FileName, Name, Argument, Value);
end;

function TSimbaScript.PreprocessorFunc(CurrentFile, Name, Argument: String; out Value: String): Boolean;
begin
  Result := True;
  Value := '';

  case Name of
    'LOADEDLIB': Value := BoolToStr(FindLoadedPlugin(Argument) <> '', True);
    'FINDLIB':   Value := BoolToStr(SimbaEnv.HasPlugin(Argument, [CurrentFile]), True);
  end;
end;

function TSimbaScript.DoCompilerMacro(Sender: TLapeCompiler; Name, Argument: lpString; out Value: lpString): Boolean;
begin
  Result := Macro(Sender.Tokenizer.FileName, Name, Argument, Value);
end;

function TSimbaScript.DoExpressMacro(Sender: TExpressCompiler; Name, Argument: String; out Value: String): Boolean;
begin
  Result := Macro(Sender.Tokenizer.FileName, Name, Argument, Value);
end;

function TSimbaScript.Macro(CurrentFile, Name, Argument: String; out Value: String): Boolean;
var
  FileName: String;
begin
  Result := True;

  case Name of
    'FINDLIB':
      begin
        Value := #39 + SimbaEnv.FindPlugin(Argument, [CurrentFile]) + #39;
      end;

    'LOADEDLIB':
      begin
        Value := #39 + FindLoadedPlugin(Argument) + #39;
      end;

    'LOADEDLIBS':
      begin
        Value := '';
        for FileName in GetLoadedPlugins() do
        begin
          if (Value <> '') then
            Value += ', ';
          Value += #39 + FileName + #39;
        end;
        Value := 'TStringArray([' + Value + '])';
      end;

    'SIMBACOMMIT':
      begin
        Value := #39 + SIMBA_COMMIT + #39;
      end;
  end;
end;

procedure TSimbaScript.DoCompilerHint(Sender: TLapeCompilerBase; Hint: lpString);
begin
  DebugLn(DEBUG_YELLOW + Hint + DEBUG_RESET_EOL);
end;

procedure TSimbaScript.DoExpressHint(Sender: TObject; const Msg: String; const DocPos: TExpressDocPos);
begin
  DebugLn(DEBUG_YELLOW + Msg + DEBUG_RESET_EOL);
end;

procedure TSimbaScript.DoCompilerFindFile(Sender: TLapeCompiler; var FileName: lpString);
begin
  FindFile(Sender.Tokenizer.FileName, FileName);
end;

procedure TSimbaScript.DoExpressFindFile(Sender: TExpressCompiler; var FileName: String);
begin
  FindFile(Sender.Tokenizer.FileName, FileName);
end;

procedure TSimbaScript.FindFile(CurrentFile: String; var FileName: String);
var
  IncludeFile: String;
begin
  IncludeFile := SimbaEnv.FindInclude(FileName, [TSimbaPath.PathExtractDir(CurrentFile)]);
  if (IncludeFile <> '') then
    FileName := IncludeFile;
end;

function TSimbaScript.DoCompilerHandleDirective(Sender: TLapeCompiler; Directive, Argument: lpString; InPeek, InIgnore: Boolean): Boolean;
begin
  try
    Result := HandleDirective(Sender.Tokenizer.FileName, Directive, Argument, InPeek or InIgnore);
  except
    on E: Exception do
      raise lpException.Create(E.Message, Sender.DocPos);
  end;
end;

function TSimbaScript.DoExpressHandleDirective(Sender: TExpressCompiler; Directive, Argument: String; InPeek, InIgnore: Boolean): Boolean;
begin
  Result := HandleDirective(Sender.Tokenizer.FileName, Directive, Argument, InPeek or InIgnore);
end;

function TSimbaScript.HandleDirective(CurrentFile, Directive, Argument: String; Ignore: Boolean): Boolean;
var
  Plugin: TSimbaScriptPlugin;
begin
  Result := False;

  case Directive.ToUpper() of
    'LOADLIB':
      begin
        Result := True;
        if Ignore then
          Exit;

        Plugin := TSimbaScriptPlugin.Create(Argument, [ExtractFileDir(CurrentFile)]);
        FPlugins.Add(Plugin);
        Plugin.Import(FCompiler);
      end;
  end;
end;

function TSimbaScript.GetState: ESimbaScriptState;
begin
  Result := ESimbaScriptState.NONE;

  if FExpressRunning then
    if FUserTerminated then
      Result := ESimbaScriptState.STOP
    else if FCompiler.Express.isPaused() then
      Result := ESimbaScriptState.PAUSED
    else
      Result := ESimbaScriptState.RUNNING;

  if (FCodeRunner <> nil) then
    if FCodeRunner.isRunning then
      Result := ESimbaScriptState.RUNNING
    else if FCodeRunner.isStopped then
      Result := ESimbaScriptState.STOP
    else if FCodeRunner.isPaused then
      Result := ESimbaScriptState.PAUSED;
end;

function TSimbaScript.Compile: Boolean;
begin
  FCompiler := TScriptCompiler.Create(FScript, FScriptFileName, FUseExpress);
  if FHints then
    FCompiler.Options := FCompiler.Options + [lcoHints]
  else
    FCompiler.Options := FCompiler.Options - [lcoHints];

  FCompiler.addPreprocessorMacro('FINDLIB', @DoCompilerMacro);
  FCompiler.addPreprocessorMacro('LOADEDLIB', @DoCompilerMacro);
  FCompiler.addPreprocessorMacro('LOADEDLIBS', @DoCompilerMacro);
  FCompiler.addPreprocessorMacro('SIMBACOMMIT', @DoCompilerMacro);

  FCompiler.addPreprocessorFunc('LOADEDLIB', @DoCompilerPreprocessorFunc);
  FCompiler.addPreprocessorFunc('FINDLIB', @DoCompilerPreprocessorFunc);

  FCompiler.OnFindFile := @DoCompilerFindFile;
  FCompiler.OnHint := @DoCompilerHint;
  FCompiler.OnHandleDirective := @DoCompilerHandleDirective;

  if FUseExpress then
    with FCompiler.Express do
    begin
      addPreprocessorMacro('FINDLIB', @DoExpressMacro);
      addPreprocessorMacro('LOADEDLIB', @DoExpressMacro);
      addPreprocessorMacro('LOADEDLIBS', @DoExpressMacro);
      addPreprocessorMacro('SIMBACOMMIT', @DoExpressMacro);

      addPreprocessorFunc('LOADEDLIB', @DoExpressPreprocessorFunc);
      addPreprocessorFunc('FINDLIB', @DoExpressPreprocessorFunc);

      ExplicitSelf := True; // lcoExplicitSelf below
      OnFindFile := @DoExpressFindFile;
      OnHandleDirective := @DoExpressHandleDirective;
      if FHints then
        OnHint := @DoExpressHint;
    end;

  if (FSimbaCommunication = nil) then
    FCompiler.addBaseDefine('SIMBAHEADLESS');

  FCompiler.Options := FCompiler.Options + [lcoAutoInvoke, lcoExplicitSelf, lcoAutoObjectify, lcoRelativeFileNames] - [lcoInheritableRecords];

  AddSimbaInternalMethods(Self);
  AddSimbaImports(Self);

  FCompileTime := HighResolutionTime();
  FCompiler.Compile();
  FCompileTime := HighResolutionTime() - FCompileTime;

  Result := True;
end;

function TSimbaScript.Run: Boolean;
var
  I: Integer;
begin
  FRunningTime := HighResolutionTime();
  try
    if FUseExpress then
    begin
      FExpressRunning := True;
      FCompiler.RunExpress();
    end else
    begin
      FCodeRunner := TLapeCodeRunner.Create(FCompiler.Emitter);
      FCodeRunner.Run();
    end;
  finally
    FExpressRunning := False;
    FRunningTime := HighResolutionTime() - FRunningTime;

    for I := 0 to FPlugins.Count - 1 do
      FPlugins[I].CallOnStop();

    if FUserTerminated then
      FCompiler.CallProc('_CallOnUserTerminate');
    FCompiler.CallProc('_CallOnTerminate');
  end;

  Result := True;
end;

procedure TSimbaScript.Dump(FileName: String);
var
  I: Integer;
begin
  FCompiler := TScriptCompiler.CreateDump();

  AddSimbaInternalMethods(Self);
  AddSimbaImports(Self);

  with TStringList.Create() do
  try
    LineBreak := #0;
    for I := 0 to FCompiler.Dump.Count - 1 do
      Values[FCompiler.Dump[I].Name] := Values[FCompiler.Dump[I].Name] + FCompiler.Dump[I].Value + LineEnding;

    SaveToFile(FileName);
  finally
    Free();
  end;
end;

constructor TSimbaScript.Create;
begin
  inherited Create();

  FPlugins := TSimbaScriptPluginList.Create(True);
end;

constructor TSimbaScript.Create(Communication: TSimbaScriptCommunication);
begin
  Create();

  FSimbaCommunication := Communication;
  FScript := FSimbaCommunication.GetScript(FScriptFileName);
end;

constructor TSimbaScript.Create(FileName: String; Communication: TSimbaScriptCommunication);
begin
  Create();

  FSimbaCommunication := Communication;

  FScriptFileName := FileName;
  FScript := TSimbaFile.FileRead(FileName);
end;

destructor TSimbaScript.Destroy;
begin
  if (FCompiler <> nil) then
    FreeAndNil(FCompiler);
  if (FPlugins <> nil) then
    FreeAndNil(FPlugins);
  if (FSimbaCommunication <> nil) then
    FreeAndNil(FSimbaCommunication);
  if (FCodeRunner <> nil) then
    FreeAndNil(FCodeRunner);

  inherited Destroy();
end;

procedure TSimbaScript.SetState(Value: ESimbaScriptState);
var
  I: Integer;
begin
  if (FCodeRunner = nil) and (not FExpressRunning) then
    Exit;

  case Value of
    ESimbaScriptState.RUNNING:
      begin
        for I := 0 to FPlugins.Count - 1 do
          FPlugins[I].CallOnResume();
        FCompiler.CallProc('_CallOnResume');
        if FExpressRunning then
          FCompiler.Express.Resume()
        else
          FCodeRunner.Resume();
      end;

    ESimbaScriptState.PAUSED:
      begin
        if FExpressRunning then
          FCompiler.Express.Pause()
        else
          FCodeRunner.Pause();
        for I := 0 to FPlugins.Count - 1 do
          FPlugins[I].CallOnPause();
        FCompiler.CallProc('_CallOnPause');
      end;

    ESimbaScriptState.STOP:
      begin
        FUserTerminated := True;
        if FExpressRunning then
          FCompiler.Express.Stop()
        else
          FCodeRunner.Stop();
      end;
  end;

  if (FSimbaCommunication <> nil) then
    FSimbaCommunication.ScriptStateChanged(Value);
end;

end.

