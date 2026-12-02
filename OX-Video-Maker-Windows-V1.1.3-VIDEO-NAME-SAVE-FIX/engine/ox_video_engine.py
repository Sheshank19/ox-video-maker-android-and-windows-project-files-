#!/usr/bin/env python3
"""OX Video Maker engine v1.4.

Key behaviors:
- Optional promo video.
- Custom promo time may be 00:00:00 (promo first) or exactly story end.
- Story/poster sections remain ~0.2 FPS, but segment end timestamps are exact
  to within the image demuxer timebase (~40 ms) so promo A/V stays synchronized.
- 1080p High Quality or 720p Efficient output.
- Promo is re-timestamped from zero and encoded at higher quality.
"""
import argparse, json, os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path

AUDIO_EXTS={'.mp3','.wav','.m4a','.aac','.flac','.ogg','.opus','.wma','.m4b'}
IMAGE_EXTS={'.png','.jpg','.jpeg','.webp','.bmp'}
_APP_ROOT=Path(__file__).resolve().parent.parent
_TOOLS=_APP_ROOT/'tools'
if _TOOLS.exists(): os.environ['PATH']=str(_TOOLS)+os.pathsep+os.environ.get('PATH','')

def natural_key(p): return [int(x) if x.isdigit() else x for x in re.split(r'(\d+)', Path(p).name.lower())]
def fmt_time(x):
    x=max(0,int(round(x))); h,r=divmod(x,3600); m,s=divmod(r,60)
    return f'{h}h {m:02d}m {s:02d}s' if h else (f'{m}m {s:02d}s' if m else f'{s}s')
def emit(event,**kw): print('@OXEVENT '+json.dumps({'event':event,**kw},ensure_ascii=True),flush=True)
def run_json(cmd):
    p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,check=True); return json.loads(p.stdout)
def duration(p): return float(run_json(['ffprobe','-v','error','-show_entries','format=duration','-of','json',str(p)])['format']['duration'])
def streams(p): return run_json(['ffprobe','-v','error','-show_entries','stream=codec_type,codec_name,sample_rate,channels,width,height,pix_fmt,r_frame_rate,avg_frame_rate','-of','json',str(p)]).get('streams',[])
def audio_info(p):
    for s in streams(p):
        if s.get('codec_type')=='audio': return s
    return None

def promo_video_info(p):
    for s in streams(p):
        if s.get('codec_type')=='video': return s
    return None

def promo_can_passthrough(p,width,height):
    info=promo_video_info(p)
    if not info: return False
    pix=(info.get('pix_fmt') or '').lower()
    return info.get('codec_name')=='h264' and int(info.get('width') or 0)==width and int(info.get('height') or 0)==height and (not pix or pix in ('yuv420p','yuvj420p'))

def compatible_fast_aac(files):
    infos=[audio_info(p) for p in files]
    return bool(infos) and all(i and i.get('codec_name')=='aac' and str(i.get('sample_rate'))=='48000' and int(i.get('channels') or 0)==2 for i in infos)
def qconcat_path(p): return str(p).replace("'", "'\\''")

def parse_time_value(value):
    if isinstance(value,(int,float)): return float(value)
    text=str(value).strip()
    if not text: raise ValueError('Custom promo time is empty')
    if text.replace('.','',1).isdigit(): return float(text)
    parts=text.split(':')
    if len(parts) not in (2,3) or any(not x.strip().isdigit() for x in parts):
        raise ValueError('Use MM:SS or HH:MM:SS for a custom promo time')
    nums=[int(x) for x in parts]
    if len(nums)==2:
        m,s=nums
        if s>=60: raise ValueError('Seconds must be below 60')
        return m*60+s
    h,m,s=nums
    if m>=60 or s>=60: raise ValueError('Minutes and seconds must be below 60')
    return h*3600+m*60+s

def ffmpeg_progress(cmd, expected, stage):
    start=time.monotonic(); out=0.0; speed=None; last=0.0
    proc=subprocess.Popen(cmd+['-progress','pipe:1','-nostats'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1)
    assert proc.stdout is not None
    for raw in proc.stdout:
        line=raw.strip()
        if '=' not in line: continue
        k,v=line.split('=',1)
        if k in ('out_time_us','out_time_ms'):
            try: out=int(v)/1_000_000.0
            except Exception: pass
        elif k=='speed': speed=v
        elif k=='progress':
            now=time.monotonic()
            if now-last>=0.8 or v=='end':
                el=now-start; pct=min(100,max(0,out/expected*100 if expected else 0)); eta=None
                if out>1 and el>.5:
                    rate=out/el
                    if rate>0: eta=max(0,(expected-out)/rate)
                emit('progress',stage=stage,percent=round(pct,2),elapsed_seconds=round(el,1),eta_seconds=None if eta is None else round(eta,1),speed=speed)
                last=now
    rc=proc.wait()
    if rc: raise RuntimeError(f'{stage} failed (FFmpeg exit {rc})')
    return time.monotonic()-start

def benchmark_promo(promo, width, height):
    sample=min(8.0,duration(promo))
    t=time.monotonic()
    subprocess.run(['ffmpeg','-y','-hide_banner','-loglevel','error','-t',str(sample),'-i',str(promo),'-vf',f'scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1','-an','-c:v','libx264','-preset','ultrafast','-crf','20','-pix_fmt','yuv420p','-f','null','-'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True)
    return sample/max(.05,time.monotonic()-t)

def write_still_timeline(path:Path, poster:Path, seconds:float):
    """Create ffconcat timeline with 5s frames and a shortened final frame."""
    if seconds<=0: return
    chunks=int(seconds//5.0); rem=seconds-(chunks*5.0)
    lines=['ffconcat version 1.0']
    for _ in range(chunks):
        lines += [f"file '{qconcat_path(poster)}'", 'duration 5']
    if rem>0.0005:
        lines += [f"file '{qconcat_path(poster)}'", f'duration {rem:.6f}']
    # concat image timelines need a final repeated file so the preceding duration is honored.
    lines += [f"file '{qconcat_path(poster)}'"]
    path.write_text('\n'.join(lines)+'\n',encoding='utf-8')

def build_still_video(poster:Path, seconds:float, out:Path, work:Path, label:str, width:int, height:int):
    if seconds<=0.0005: return False
    tl=work/(out.stem+'.ffconcat'); write_still_timeline(tl,poster,seconds)
    vf=f'scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1'
    cmd=['ffmpeg','-y','-hide_banner','-loglevel','warning','-f','concat','-safe','0','-i',str(tl),'-an','-vf',vf,'-c:v','libx264','-preset','ultrafast','-tune','stillimage','-crf','30','-pix_fmt','yuv420p','-profile:v','high','-level','4.1','-fps_mode','vfr','-video_track_timescale','90000',str(out)]
    ffmpeg_progress(cmd,seconds,label)
    return True

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--config'); ap.add_argument('--poster'); ap.add_argument('--promo')
    ap.add_argument('--audio',nargs='+'); ap.add_argument('--insert-mode',choices=['custom','after-first','after-episode'],default='after-first')
    ap.add_argument('--insert-at',default='00:00:00'); ap.add_argument('--after-episode',type=int,default=1)
    ap.add_argument('--preserve-order',action='store_true'); ap.add_argument('--output'); ap.add_argument('--work-dir'); ap.add_argument('--keep-work',action='store_true')
    ap.add_argument('--quality',choices=['1080p','720p'],default='1080p')
    a=ap.parse_args()
    if a.config:
        cfg=json.loads(Path(a.config).read_text(encoding='utf-8-sig'))
        a.poster=cfg.get('poster'); a.promo=cfg.get('promo') or None; a.audio=cfg.get('audio') or []
        a.insert_mode=cfg.get('insert_mode','after-first'); a.insert_at=cfg.get('insert_at','00:00:00')
        a.after_episode=int(cfg.get('after_episode',1) or 1); a.preserve_order=bool(cfg.get('preserve_order',True))
        a.output=cfg.get('output'); a.work_dir=cfg.get('work_dir'); a.keep_work=bool(cfg.get('keep_work',False)); a.quality=cfg.get('quality','1080p')
    if not a.poster or not a.audio or not a.output: raise SystemExit('Poster, audio files and output are required')
    for tool in ('ffmpeg','ffprobe'):
        if not shutil.which(tool): raise SystemExit(f'{tool} is missing')
    poster=Path(a.poster).resolve(); output=Path(a.output).resolve(); promo=Path(a.promo).resolve() if a.promo else None
    unique=list(dict.fromkeys(str(Path(x).resolve()) for x in a.audio)); audios=[Path(x) for x in unique] if a.preserve_order else sorted((Path(x) for x in unique),key=natural_key)
    if not poster.exists() or poster.suffix.lower() not in IMAGE_EXTS: raise SystemExit('Poster missing/unsupported')
    if promo and not promo.exists(): raise SystemExit('Promo missing')
    if not audios or any(not p.exists() or p.suffix.lower() not in AUDIO_EXTS for p in audios): raise SystemExit('Audio missing/unsupported')
    width,height=(1920,1080) if a.quality=='1080p' else (1280,720)

    emit('status',message='Analyzing files'); adurs=[duration(p) for p in audios]; story=sum(adurs); pdur=duration(promo) if promo else 0.0
    insert_at=0.0
    if promo:
        if a.insert_mode=='after-first': insert_at=adurs[0]
        elif a.insert_mode=='after-episode':
            if not (1 <= int(a.after_episode) <= len(adurs)): raise SystemExit(f'Choose an episode between 1 and {len(adurs)}')
            insert_at=sum(adurs[:int(a.after_episode)])
        else: insert_at=parse_time_value(a.insert_at)
        if not (0 <= insert_at <= story): raise SystemExit('Promo position must be between 00:00:00 and the story end')
        if not any(s.get('codec_type')=='audio' for s in streams(promo)): raise SystemExit('Promo must contain audio')
    fast=compatible_fast_aac(audios)
    print('\nAudio order:'); [print(f'  {i:02d}. {p.name} ({fmt_time(d)})') for i,(p,d) in enumerate(zip(audios,adurs),1)]
    print(f'\nStory duration : {fmt_time(story)}\nPromo          : {"None" if not promo else fmt_time(pdur)}\nInsert at      : {"N/A" if not promo else fmt_time(insert_at)}\nFinal duration : {fmt_time(story+pdur)}\nQuality        : {a.quality}\nAudio path     : {"FAST AAC COPY" if fast else "COMPATIBILITY CONVERT"}')
    emit('status',message='Estimating processing time')
    promo_passthrough=bool(promo and promo_can_passthrough(promo,width,height))
    if promo:
        if promo_passthrough:
            ps=None; estimate=story/(500 if fast else 35)+18
        else:
            ps=benchmark_promo(promo,width,height); estimate=pdur/max(.1,ps)+story/(500 if fast else 35)+15
    else:
        ps=None; estimate=story/(700 if fast else 35)+8
    emit('estimate',estimated_seconds=round(estimate),final_duration_seconds=round(story+pdur,3),fast_audio_path=fast,promo_benchmark_speed=None if ps is None else round(ps,2))
    print(f'Promo video path: {"ORIGINAL QUALITY COPY" if promo_passthrough else ("HIGH QUALITY ENCODE" if promo else "OFF")}')
    print(f'Approx. creation time: {fmt_time(estimate)} (updates while processing)\n')

    output.parent.mkdir(parents=True,exist_ok=True)
    td=None
    if a.work_dir: work=Path(a.work_dir).resolve(); work.mkdir(parents=True,exist_ok=True)
    else: td=tempfile.TemporaryDirectory(prefix='oxvm_'); work=Path(td.name)
    storyfile=work/'story.m4a'; finalaudio=work/'final_audio.m4a'; promovid=work/'promo_video.mp4'; pre=work/'pre.mp4'; post=work/'post.mp4'; joined=work/'joined_video.mp4'
    total=time.monotonic()

    emit('stage',index=1,total=6,name='Combining story audio')
    if fast:
        lst=work/'story_list.txt'; lst.write_text(''.join(f"file '{qconcat_path(p)}'\n" for p in audios),encoding='utf-8')
        subprocess.run(['ffmpeg','-y','-hide_banner','-loglevel','warning','-fflags','+genpts','-f','concat','-safe','0','-i',str(lst),'-vn','-c:a','copy',str(storyfile)],check=True)
        emit('progress',stage='Combining story audio',percent=100.0,elapsed_seconds=0,eta_seconds=0,speed='copy')
    else:
        cmd=['ffmpeg','-y','-hide_banner','-loglevel','warning']; filt=[]; labs=[]
        for i,p in enumerate(audios):
            cmd += ['-i',str(p)]; filt.append(f'[{i}:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,asetpts=PTS-STARTPTS[a{i}]'); labs.append(f'[a{i}]')
        filt.append(''.join(labs)+f'concat=n={len(audios)}:v=0:a=1[outa]'); cmd += ['-filter_complex',';'.join(filt),'-map','[outa]','-c:a','aac','-b:a','160k','-ar','48000',str(storyfile)]
        ffmpeg_progress(cmd,story,'Combining story audio')
    story=duration(storyfile); postdur=story-insert_at if promo else story

    emit('stage',index=2,total=6,name='Preparing promo')
    if promo:
        if promo_passthrough:
            cmd=['ffmpeg','-y','-hide_banner','-loglevel','warning','-fflags','+genpts','-i',str(promo),'-map','0:v:0','-an','-c:v','copy','-video_track_timescale','90000','-avoid_negative_ts','make_zero','-movflags','+faststart',str(promovid)]
            promo_elapsed=ffmpeg_progress(cmd,pdur,'Preparing promo - original quality copy')
        else:
            crf='20' if a.quality=='1080p' else '22'
            vf=f'setpts=PTS-STARTPTS,scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1'
            cmd=['ffmpeg','-y','-hide_banner','-loglevel','warning','-i',str(promo),'-map','0:v:0','-an','-vf',vf,'-c:v','libx264','-preset','ultrafast','-crf',crf,'-pix_fmt','yuv420p','-profile:v','high','-level','4.1','-fps_mode','passthrough','-video_track_timescale','90000','-movflags','+faststart',str(promovid)]
            promo_elapsed=ffmpeg_progress(cmd,pdur,'Preparing promo video')
        emit('estimate',estimated_seconds=round((time.monotonic()-total)+(story/(500 if fast else 35))+12),final_duration_seconds=round(story+pdur,3),fast_audio_path=fast,promo_benchmark_speed=None if promo_passthrough else round(pdur/max(.1,promo_elapsed),2))
    else:
        emit('progress',stage='No promo selected',percent=100.0,elapsed_seconds=0,eta_seconds=0,speed='skip')

    emit('stage',index=3,total=6,name='Building final audio')
    if promo:
        parts=[]; filt=[]
        if insert_at>0.0005:
            filt.append(f'[0:a]atrim=start=0:end={insert_at:.6f},asetpts=PTS-STARTPTS[prea]'); parts.append('[prea]')
        filt.append(f'[1:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,atrim=start=0:end={pdur:.6f},asetpts=PTS-STARTPTS[promoa]'); parts.append('[promoa]')
        if story-insert_at>0.0005:
            filt.append(f'[0:a]atrim=start={insert_at:.6f},asetpts=PTS-STARTPTS[posta]'); parts.append('[posta]')
        filt.append(''.join(parts)+f'concat=n={len(parts)}:v=0:a=1[outa]')
        cmd=['ffmpeg','-y','-hide_banner','-loglevel','warning','-i',str(storyfile),'-i',str(promo),'-filter_complex',';'.join(filt),'-map','[outa]','-c:a','aac','-b:a','160k','-ar','48000',str(finalaudio)]
        ffmpeg_progress(cmd,story+pdur,'Building final audio')
    else:
        shutil.copy2(storyfile,finalaudio); emit('progress',stage='Building final audio',percent=100.0,elapsed_seconds=0,eta_seconds=0,speed='copy')

    emit('stage',index=4,total=6,name='Creating 0.2 FPS story video')
    segment_files=[]
    if promo:
        if build_still_video(poster,insert_at,pre,work,'Story video before promo',width,height): segment_files.append(pre)
        segment_files.append(promovid)
        if build_still_video(poster,postdur,post,work,'Story video after promo',width,height): segment_files.append(post)
    else:
        if build_still_video(poster,story,pre,work,'Story video',width,height): segment_files.append(pre)

    emit('stage',index=5,total=6,name='Joining video sections')
    if len(segment_files)==1:
        shutil.copy2(segment_files[0],joined)
    else:
        vl=work/'video_list.txt'; vl.write_text(''.join(f"file '{qconcat_path(x)}'\n" for x in segment_files),encoding='utf-8')
        subprocess.run(['ffmpeg','-y','-hide_banner','-loglevel','warning','-f','concat','-safe','0','-i',str(vl),'-map','0:v:0','-c:v','copy','-an','-movflags','+faststart',str(joined)],check=True)
    emit('progress',stage='Joining video sections',percent=100.0,elapsed_seconds=0,eta_seconds=0,speed='copy')

    emit('stage',index=6,total=6,name='Finalizing MP4')
    subprocess.run(['ffmpeg','-y','-hide_banner','-loglevel','warning','-i',str(joined),'-i',str(finalaudio),'-map','0:v:0','-map','1:a:0','-c','copy','-shortest','-movflags','+faststart',str(output)],check=True)
    elapsed=time.monotonic()-total; odur=duration(output); size=output.stat().st_size
    emit('complete',output=str(output),processing_seconds=round(elapsed,1),duration_seconds=round(odur,3),size_bytes=size)
    print(f'\nVIDEO COMPLETED\nOutput          : {output}\nProcessing time : {fmt_time(elapsed)}\nFinal duration  : {fmt_time(odur)}\nFile size       : {size/1024/1024:.1f} MB')

if __name__=='__main__':
    try: main()
    except subprocess.CalledProcessError as e: print(f'ERROR: FFmpeg command failed ({e.returncode})',file=sys.stderr); sys.exit(e.returncode or 1)
    except Exception as e: print('ERROR:',e,file=sys.stderr); sys.exit(1)
