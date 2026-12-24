// Window-specific Windows Graphics Capture for independent, non-timed pixel witnesses.
// No monitor API; never reads any other window. Frame timestamp is SystemRelativeTime,
// not copy completion, invocation time, a fabricated display timestamp or a frame counter.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <dwmapi.h>
#include <d3d11.h>
#include <dxgi.h>
#include <roapi.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <cstdint>
#include <cstring>
#include <limits>
#include <memory>
#include <vector>

using namespace winrt;
namespace gc = winrt::Windows::Graphics::Capture;
namespace dx = winrt::Windows::Graphics::DirectX;
namespace d3 = dx::Direct3D11;

namespace {
void require(bool ok, HRESULT e = E_FAIL) { if (!ok) throw hresult_error(e); }
struct Capture {
    HWND h; DWORD pid;
    bool uninitialize = false;
    com_ptr<ID3D11Device> gpu;
    com_ptr<ID3D11DeviceContext> ctx;
    com_ptr<ID3D11Texture2D> staging;
    gc::GraphicsCaptureItem item{nullptr};
    gc::Direct3D11CaptureFramePool pool{nullptr};
    gc::GraphicsCaptureSession session{nullptr};
    std::vector<uint8_t> rgb;
    int64_t stamp = 0;
    int w = 0, height = 0;
    explicit Capture(HWND hwnd, DWORD process) : h(hwnd), pid(process) {}
    void verify() const {
        DWORD actual = 0;
        require(IsWindow(h) && GetWindowThreadProcessId(h, &actual) && actual == pid,
                E_ACCESSDENIED);
        require(GetAncestor(h, GA_ROOT) == h && IsWindowVisible(h) && !IsIconic(h),
                HRESULT_FROM_WIN32(ERROR_INVALID_WINDOW_HANDLE));
        // Focus/sampled occlusion are additionally recorded by the driver. Unlike a monitor
        // capture, WGC never includes an overlapping application, with or without focus.
    }
    void start() {
        verify();
        auto hr = RoInitialize(RO_INIT_MULTITHREADED);
        if (hr == S_OK || hr == S_FALSE) uninitialize = true;
        else if (hr != RPC_E_CHANGED_MODE) check_hresult(hr);
        require(gc::GraphicsCaptureSession::IsSupported(), E_NOTIMPL);
        auto factory = get_activation_factory<gc::GraphicsCaptureItem, IGraphicsCaptureItemInterop>();
        check_hresult(factory->CreateForWindow(h, guid_of<gc::GraphicsCaptureItem>(), put_abi(item)));
        check_hresult(D3D11CreateDevice(nullptr,D3D_DRIVER_TYPE_HARDWARE,nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,nullptr,0,D3D11_SDK_VERSION,gpu.put(),nullptr,ctx.put()));
        auto gi = gpu.as<IDXGIDevice>();
        com_ptr<::IInspectable> ins;
        check_hresult(CreateDirect3D11DeviceFromDXGIDevice(gi.get(), ins.put()));
        auto winDev = ins.as<d3::IDirect3DDevice>();
        pool = gc::Direct3D11CaptureFramePool::CreateFreeThreaded(winDev,
            dx::DirectXPixelFormat::B8G8R8A8UIntNormalized,3,item.Size());
        session = pool.CreateCaptureSession(item);
        session.IsCursorCaptureEnabled(false);
        session.StartCapture();
    }
    ~Capture() {
        try { if (session) session.Close(); } catch (...) {}
        try { if (pool) pool.Close(); } catch (...) {}
        session = nullptr; pool = nullptr; item = nullptr;
        staging = nullptr; ctx = nullptr; gpu = nullptr;
        if (uninitialize) RoUninitialize();
    }
    void sample(gc::Direct3D11CaptureFrame const& f) {
        const auto sz = f.ContentSize();
        RECT frame{}, wr{}, cr{}; POINT p{};
        require(GetClientRect(h,&cr) && ClientToScreen(h,&p) && GetWindowRect(h,&wr));
        auto same = [&](RECT const& r) {
            return r.right-r.left==sz.Width && r.bottom-r.top==sz.Height;
        };
        bool extended = SUCCEEDED(DwmGetWindowAttribute(h,DWMWA_EXTENDED_FRAME_BOUNDS,&frame,sizeof frame));
        if (!extended || !same(frame)) {
            require(same(wr), HRESULT_FROM_WIN32(ERROR_INVALID_DATA));
            frame = wr;
        }
        int width=cr.right-cr.left, high=cr.bottom-cr.top, x=p.x-frame.left, y=p.y-frame.top;
        require(width>0 && high>0 && x>=0 && y>=0 && x+width<=sz.Width && y+high<=sz.Height);
        auto surface = f.Surface().as<::Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess>();
        com_ptr<ID3D11Texture2D> original;
        check_hresult(surface->GetInterface(__uuidof(ID3D11Texture2D),original.put_void()));
        D3D11_TEXTURE2D_DESC desc{}; original->GetDesc(&desc);
        require((UINT)(x+width)<=desc.Width && (UINT)(y+high)<=desc.Height
                && desc.Format==DXGI_FORMAT_B8G8R8A8_UNORM, E_UNEXPECTED);
        if (!staging || w!=width || height!=high) {
            D3D11_TEXTURE2D_DESC sd{};
            sd.Width=width; sd.Height=high; sd.MipLevels=1; sd.ArraySize=1; sd.Format=desc.Format;
            sd.SampleDesc.Count=1; sd.Usage=D3D11_USAGE_STAGING; sd.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
            staging=nullptr; check_hresult(gpu->CreateTexture2D(&sd,nullptr,staging.put()));
            w=width; height=high; rgb.resize(size_t(w)*height*3);
        }
        D3D11_BOX src{(UINT)x,(UINT)y,0,(UINT)(x+w),(UINT)(y+height),1};
        ctx->CopySubresourceRegion(staging.get(),0,0,0,0,original.get(),0,&src);
        D3D11_MAPPED_SUBRESOURCE mapped{};
        check_hresult(ctx->Map(staging.get(),0,D3D11_MAP_READ,0,&mapped));
        for (int j=0;j<height;++j) {
            auto* in = static_cast<uint8_t const*>(mapped.pData)+j*mapped.RowPitch;
            auto* out = rgb.data()+size_t(j)*w*3;
            for (int i=0;i<w;++i) {
                out[3*i]=in[4*i+2]; out[3*i+1]=in[4*i+1]; out[3*i+2]=in[4*i];
            }
        }
        ctx->Unmap(staging.get(),0);
        stamp=f.SystemRelativeTime().count();  // 100 ns units on the same QPC epoch.
        require(stamp>0 && stamp<std::numeric_limits<int64_t>::max());
    }
    void read(uint8_t* out,int width,int high,int64_t* time100,int* changed) {
        verify();
        gc::Direct3D11CaptureFrame latest{nullptr};
        // Bounded queue drain. No synthetic image is produced if the compositor has
        // not submitted anything: the old source timestamp/pixels are both retained.
        for(int i=0;i<8;++i) {
            auto f=pool.TryGetNextFrame();
            if(!f) break;
            latest=f;
        }
        *changed=latest?1:0;
        if(latest) sample(latest);
        if(!stamp) throw hresult_error(HRESULT_FROM_WIN32(ERROR_NO_DATA));
        require(width==w && high==height,E_INVALIDARG);
        verify();
        memcpy(out,rgb.data(),rgb.size()); *time100=stamp;
    }
};
}
#define WGC_EXPORT extern "C" __declspec(dllexport)
WGC_EXPORT uint32_t __cdecl wgc_abi_version() noexcept { return 1; }
WGC_EXPORT HRESULT __cdecl wgc_start(HWND h,DWORD pid,void** out) noexcept {
    if (!out) return E_POINTER;
    *out=nullptr;
    try {
        auto cap=std::make_unique<Capture>(h,pid); cap->start(); *out=cap.release(); return S_OK;
    } catch (...) { return to_hresult(); }
}
WGC_EXPORT HRESULT __cdecl wgc_read(void* s,uint8_t* rgb,int width,int high,int64_t* time100,int* changed) noexcept {
    if(!s||!rgb||!time100||!changed) return E_POINTER;
    try { static_cast<Capture*>(s)->read(rgb,width,high,time100,changed);return S_OK; }
    catch (...) { return to_hresult(); }
}
WGC_EXPORT void __cdecl wgc_close(void* s) noexcept { delete static_cast<Capture*>(s); }
