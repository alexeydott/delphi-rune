// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerFmx;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$IF NOT (DEFINED(MSWINDOWS) AND DEFINED(CPUX64))}
{$MESSAGE FATAL 'RuneControllerFmx requires Delphi FireMonkey for Windows x64'}
{$ENDIF}

uses System.Classes, System.SysUtils, RuneBridge, RuneHostController, RuneControllerBinding, RuneEmbeddedFmx;

type
  /// <summary>A FireMonkey error receiver, invoked outside controller-managed Rune callbacks.</summary>
  TRuneFmxControllerError = TRuneBindingError;

  /// <summary>A slot-owned lease from one portable controller to one real FireMonkey Rune presentation.</summary>
  /// <remarks>The controller is not owned. Off-callback destruction of either endpoint closes its native
  /// session. No global Application delegate is replaced. The app explicitly configures the GDI+ parent
  /// before Application.Initialize; Rune keeps its own GPU-capable child renderer.</remarks>
  TRuneFmxBinding = class(TRuneControllerBinding)
  protected
    /// <summary>Check whether another raw or managed session has already been attached to the FMX slot.</summary>
    function SlotAttached(ASlot: TComponent): Boolean; override;
    /// <summary>Identify the actual attachment independently of any recycled object or child HWND address.</summary>
    function SlotSerial(ASlot: TComponent): UInt64; override;
    /// <summary>Let the native FMX presentation borrow this prepared host without creating an extra top-level window.</summary>
    procedure AttachSlot(ASlot: TComponent; AHost: PRuneHost); override;
    /// <summary>Release the native Rune session on the FMX dispatcher before returning its host lease.</summary>
    procedure DetachSlot(ASlot: TComponent); override;
    /// <summary>Report an unhandled deferred event error to the application's existing FireMonkey exception policy.</summary>
    procedure DefaultError(E: Exception); override;
  public
    /// <summary>Bind a previously loaded controller to a free FMX slot on the main thread.</summary>
    constructor Create(AController: TRuneHostController; ASlot: TRuneFmxHost); reintroduce;
  end;

  /// <summary>Attach a prepared controller to a toolkit-owned FMX slot. The slot owns the returned binding component.</summary>
function BindRuneFmx(AController: TRuneHostController; ASlot: TRuneFmxHost): TRuneFmxBinding;

implementation

uses FMX.Forms;

constructor TRuneFmxBinding.Create(AController: TRuneHostController; ASlot: TRuneFmxHost);
begin
  inherited CreateBinding(AController, ASlot);
end;

function TRuneFmxBinding.SlotAttached(ASlot: TComponent): Boolean;
begin
  Result := TRuneFmxHost(ASlot).Adapter <> nil
end;

function TRuneFmxBinding.SlotSerial(ASlot: TComponent): UInt64;
begin
  Result := TRuneFmxHost(ASlot).AttachmentSerial
end;

procedure TRuneFmxBinding.AttachSlot(ASlot: TComponent; AHost: PRuneHost);
begin
  TRuneFmxHost(ASlot).AttachHost(AHost)
end;

procedure TRuneFmxBinding.DetachSlot(ASlot: TComponent);
begin
  TRuneFmxHost(ASlot).DetachHost
end;

procedure TRuneFmxBinding.DefaultError(E: Exception);
begin
  Application.HandleException(Self)
end;

function BindRuneFmx(AController: TRuneHostController; ASlot: TRuneFmxHost): TRuneFmxBinding;
begin
  Result := TRuneFmxBinding.Create(AController, ASlot)
end;

end.
