// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerVcl;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, RuneBridge, RuneHostController, RuneControllerBinding, RuneEmbeddedVcl;

type
  /// <summary>A VCL error receiver, invoked on the form thread outside controller-managed Rune callbacks.</summary>
  TRuneVclControllerError = TRuneBindingError;

  /// <summary>Slot-owned binding between a VCL child window and one portable controller.</summary>
  /// <remarks>VCL retains its normal application loop and native siblings. Close or free on the VCL main thread.</remarks>
  TRuneVclBinding = class(TRuneControllerBinding)
  private FStrictPolicy,FPreviousStrict:Boolean;
  protected
    /// <summary>Check whether the native child already holds a borrowed host.</summary>
    function SlotAttached(ASlot: TComponent): Boolean; override;
    /// <summary>Read the identity of the most recent successful raw host attachment.</summary>
    function SlotSerial(ASlot: TComponent): UInt64; override;
    /// <summary>Bind the borrowed host to the VCL child without opening a top-level Rune window.</summary>
    procedure AttachSlot(ASlot: TComponent; AHost: PRuneHost); override;
    /// <summary>Release the existing VCL presentation before returning its controller lease.</summary>
    procedure DetachSlot(ASlot: TComponent); override;
    /// <summary>Use the existing VCL Application.HandleException behavior for unhandled event errors.</summary>
    procedure DefaultError(E: Exception); override;
  public
    /// <summary>Attach one loaded controller to a free, parented VCL slot. The slot owns the binding.</summary>
    constructor Create(AController: TRuneHostController; ASlot: TRuneVclHost); reintroduce;
  end;

  /// <summary>Attach a loaded portable controller in a real VCL child window; the slot owns the resulting binding.</summary>
function BindRuneVcl(AController: TRuneHostController; ASlot: TRuneVclHost): TRuneVclBinding;

implementation

uses Vcl.Forms;

constructor TRuneVclBinding.Create(AController: TRuneHostController; ASlot: TRuneVclHost);
begin
  if AController<>nil then FStrictPolicy:=AController.HasOwnerCellMode;
  inherited CreateBinding(AController, ASlot)
end;

function TRuneVclBinding.SlotAttached(ASlot: TComponent): Boolean;
begin
  Result := TRuneVclHost(ASlot).Host <> nil
end;

function TRuneVclBinding.SlotSerial(ASlot: TComponent): UInt64;
begin
  Result := TRuneVclHost(ASlot).AttachmentSerial
end;

procedure TRuneVclBinding.AttachSlot(ASlot: TComponent; AHost: PRuneHost);
begin
  FPreviousStrict:=TRuneVclHost(ASlot).StrictOwnerCellInput;
  TRuneVclHost(ASlot).StrictOwnerCellInput:=FStrictPolicy or FPreviousStrict;
  try TRuneVclHost(ASlot).AttachHost(AHost)
  except TRuneVclHost(ASlot).StrictOwnerCellInput:=FPreviousStrict;raise end
end;

procedure TRuneVclBinding.DetachSlot(ASlot: TComponent);
begin
  TRuneVclHost(ASlot).DetachHost;
  TRuneVclHost(ASlot).StrictOwnerCellInput:=FPreviousStrict
end;

procedure TRuneVclBinding.DefaultError(E: Exception);
begin
  Application.HandleException(Self)
end;

function BindRuneVcl(AController: TRuneHostController; ASlot: TRuneVclHost): TRuneVclBinding;
begin
  Result := TRuneVclBinding.Create(AController, ASlot)
end;

end.
