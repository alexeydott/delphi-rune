"""Drive the isolated, two-form VCL/Pascal consumer with native Win32 events and PID-scoped Autopilot."""
from pathlib import Path
import asyncio,sys,os,json,time
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from binding_probe_support import Windows,TestDesktop,await_observed,ClientSession,stdio_client,StdioServerParameters,json_call,artifact,parse_args
async def run(args):
    exe, dll = args.exe, args.lib
    os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
    proof={'exe':artifact(exe),'dll':artifact(dll),'private_desktop':True}
    with TestDesktop() as d:
        app=d.spawn(exe,[],exe.parent)
        try:
            win=Windows(d,app.pid)
            def find(id):
                return next((h for h,t in win.sys.windows(app.pid) if t=='Controller VCL '+id and win.class_name(h)=='TControllerVclForm'),None)
            ah=await_observed('Alpha window',lambda:find('Alpha'),15)
            bh=await_observed('Beta window',lambda:find('Beta'),15)
            def slot(hwnd):
                return await_observed('real Rune VCL child',lambda:win.child(hwnd,'TRuneVclHost'))
            def slot_click(hwnd):win.click(slot(hwnd),36,60)
            async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rd,wr):
                async with ClientSession(rd,wr) as m:
                    await m.initialize()
                    async def op(cmd,**args):
                        x=json_call(await m.call_tool(cmd,dict(pid=app.pid,**args)));assert x.get('ok',True),x;return x.get('result',x)
                    await op('attach')
                    async def state(id):
                        v=(await op('read_property',path=id+'Form',propName='State'))['value']
                        return dict((x.split('=',1)) for x in v.split(';'))
                    async def button(id,name):await op('click',path=id+'Form.'+name)
                    async def press(hwnd):
                        id='Alpha' if hwnd==ah else 'Beta'; await button(id,'FocusSlot')
                        await_observed('native target gained focus',lambda:win.focus(hwnd)==slot(hwnd),5)
                        slot_click(hwnd)
                    async def until(id,pred,what):
                        t=time.monotonic()+8
                        while time.monotonic()<t:
                            cur=await state(id)
                            if pred(cur):return cur
                            await asyncio.sleep(.08)
                        raise AssertionError((what,cur))
                    a=await until('Alpha',lambda x:0<int(x['drawn'])<=int(x['frames']) and x['currentSurfaceDrawn']=='True' and x['binding']=='True','Alpha first real draw')
                    b=await until('Beta',lambda x:0<int(x['drawn'])<=int(x['frames']) and x['currentSurfaceDrawn']=='True' and x['binding']=='True','Beta first real draw')
                    assert a['sid']!=b['sid'] and a['intact']==b['intact']=='True'
                    proof['initial_sessions']=[a['sid'],b['sid']]; await asyncio.sleep(.45)
                    await press(ah);await until('Alpha',lambda x:x['clicks']=='1','Alpha Ribbon click'); assert (await state('Beta'))['clicks']=='0'
                    assert (await op('read_property',path='AlphaForm.NativeTitle',propName='Text'))['value']=='Ribbon Alpha 1'
                    await button('Beta','NativeUpdate');assert (await state('Beta'))['label']=='From Beta' and (await state('Alpha'))['label']=='Apply'
                    await button('Alpha','OwnerClose');await until('Alpha',lambda x:x['busy']=='1' and x['lease']=='True','close checked')
                    await button('Alpha','ArmBusy');await press(ah);await until('Alpha',lambda x:x['busy']=='2' and x['binding']=='True','unsafe callback disposal refused')
                    await button('Alpha','ArmFault');await press(ah)
                    a=await until('Alpha',lambda x:x['local']=='1','deferred local error')
                    assert 'Intentional Alpha' in a['error'] and 'WRONG' not in a['error'] and a['appErrors']=='0'
                    await button('Beta','ArmFault');await press(bh)
                    b=await until('Beta',lambda x:x['appErrors']=='1','existing app OnException')
                    assert 'Intentional Beta' in b['appErr'] and b['appInNative']=='False' and b['local']=='0'
                    proof['deferred_errors']={'app':b['appErr'],'app_in_callback':b['appInNative'],'local':a['error']}
                    old_sid=a['sid'];old_serial=a['serial'];old_gen=a['gen'];old_draws=int(a['drawn']);await button('Alpha','Recreate')
                    a=await until('Alpha',lambda x:int(x['gen'])>int(old_gen) and int(x['drawn'])>old_draws and x['currentSurfaceDrawn']=='True','replacement child drew')
                    assert a['sid']==old_sid and a['serial']==old_serial and a['lease']=='True'
                    prior=int(a['clicks']); await press(ah);await until('Alpha',lambda x:int(x['clicks'])==prior+1,'recreated child input')
                    win.show(ah,0);await asyncio.sleep(.3);a=await state('Alpha');await asyncio.sleep(.5);a2=await state('Alpha')
                    assert a['frames']==a2['frames'] and a['drawn']==a2['drawn'] and a['timer']==a2['timer']=='False' and a['currentSurfaceDrawn']==a2['currentSurfaceDrawn']=='False'
                    win.show(ah,5);await until('Alpha',lambda x:x['currentSurfaceDrawn']=='True','resumed surface drew');proof['resize_and_hidden']={'generation_before':old_gen,'after':a2['gen'],'hidden_frames_both':a['frames']}
                    await button('Alpha','ArmStale');await press(ah)
                    a=await until('Alpha',lambda x:x['stale']=='1' and x['ownerErrors']=='1','retired queued notification')
                    await asyncio.sleep(.2);a=await state('Alpha')
                    assert a['local']=='1' and a['lease']=='True' and int(a['serial'])>int(old_serial)
                    proof['stale_ticket']={'local_after':a['local'],'drained_by_owner':a['ownerErrors'],'new_serial':a['serial']}
                    await button('Alpha','WrongThread');assert (await state('Alpha'))['cross']=='True'
                    await button('Alpha','ArmNested');await press(ah)
                    b=await until('Beta',lambda x:x['nested']=='1','nested callback')
                    a=await until('Alpha',lambda x:x['local']=='2','deferred after outermost callback')
                    assert b['nestedWorked']=='True' and b['nestedWrong']=='False' and 'Deferred across another' in a['error']
                    proof['nested_dispatch']={'distinct_controllers':True,'drained_inside_other_callback':True,'rearmed_once':True}
                    await button('Alpha','RawABA');a=await state('Alpha');assert a['aba']=='True'
                    proof['raw_reattachment']={'preserved_other_native_session':True,'actual_same_heap_address':a['sameAddress']}
                    await button('Alpha','RecipientGone');await button('Alpha','ArmFault');await press(ah)
                    a=await until('Alpha',lambda x:x['appErrors']=='2','cleared retired component handler')
                    assert a['local']=='2' and 'Intentional Alpha' in a['appErr'] and a['appInNative']=='False'
                    proof['removed_receiver_falls_back_to_existing_policy']=True
                    before_detach=int((await state('Beta'))['drawn'])
                    await button('Beta','Detach');b=await state('Beta');assert b['binding']==b['lease']=='False'
                    detached_draws=int(b['drawn']); assert detached_draws>=before_detach>0 and b['currentSurfaceDrawn']=='False'
                    await button('Beta','Rebind');b=await until('Beta',lambda x:x['binding']=='True' and int(x['drawn'])>detached_draws and x['currentSurfaceDrawn']=='True','rebound and drew')
                    proof['drawn_counts']={'before_recreation':old_draws,'while_detached':detached_draws,'after_rebind':int(b['drawn'])}
                    await button('Beta','FreeController');b=await state('Beta')
                    assert b['binding']==b['lease']=='False' and b['sid']=='0' and b['intact']=='True'
                    proof['controller_destroyed_first']=True
                    before_replacement=int(b['drawn']); old_serial=b['serial']
                    await button('Beta','ReplaceController');b=await until('Beta',lambda x:x['lease']=='True' and int(x['serial'])>int(old_serial) and int(x['drawn'])>before_replacement and x['currentSurfaceDrawn']=='True','replacement controller drew')
                    await press(bh);await until('Beta',lambda x:x['clicks']=='2','replacement routes Ribbon exactly once')
                    proof['both_owner_sibling_orders_live_at_exit']=True
                    assert int(b['idle'])>0 and int(b['messages'])>0;proof['preserved_app_delegates']=['OnMessage','OnIdle','OnException']
                    await press(ah);a=await until('Alpha',lambda x:int(x['clicks'])>prior+1,'other form still alive')
                    assert a['intact']=='True' and a['appErrors']=='2'
                    win.sys.post(ah,0x10,0,0)
            assert app.wait(12)==0;proof['normal_exit_with_remaining_binding']=True
        finally:
            if app.poll() is None:app.kill()
            app.close()
    (args.out/'acceptance.json').write_text(json.dumps(proof,indent=2),encoding='utf8')
    print(json.dumps(proof,indent=2))
if __name__=='__main__':asyncio.run(run(parse_args(__doc__)))
