unit ProjectionVclFixture;
interface
uses Vcl.Forms,Vcl.Controls,Vcl.StdCtrls,Vcl.ExtCtrls,System.Classes;
type
  TProjectionVclForm = class(TForm)
    Body:TPanel;
    Heading:TLabel;
    Draft:TEdit;
    Apply:TButton;
    Included:TCheckBox;
    Details:TLabel;
    HiddenGroup:TPanel;
    HiddenButton:TButton;
    DisabledGroup:TPanel;
    BlockedButton:TButton;
    procedure DraftChange(Sender:TObject);
    procedure ApplyClick(Sender:TObject);
    procedure IncludeClick(Sender:TObject);
    procedure ForbiddenClick(Sender:TObject);
    procedure SourceShow(Sender:TObject);
  public Edits,Applies,Toggles,Shows,Forbidden:Integer;
  end;
implementation
{$R *.dfm}
uses System.SysUtils;
procedure TProjectionVclForm.DraftChange(Sender:TObject);
begin Inc(Edits);Details.Caption:='Edited: '+Draft.Text end;
procedure TProjectionVclForm.ApplyClick(Sender:TObject);
begin Inc(Applies);Details.Caption:='Applied: '+Draft.Text end;
procedure TProjectionVclForm.IncludeClick(Sender:TObject);
begin Inc(Toggles);if Included.Checked then Details.Caption:='Included' else Details.Caption:='Not included' end;
procedure TProjectionVclForm.ForbiddenClick(Sender:TObject);
begin Inc(Forbidden) end;
procedure TProjectionVclForm.SourceShow(Sender:TObject);
begin Inc(Shows) end;
end.
