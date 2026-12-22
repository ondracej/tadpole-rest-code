function R = recoverAvi(src, varargin)
%RECOVERAVI  Rebuild AVI files whose header was never written (recording
%not closed properly, e.g. Matrox capture stopped abruptly).
%
%   recoverAvi('G:\...\video_corrupt.avi')                 % one file
%   recoverAvi('G:\Tadpoles\5Tadpoles_Grp2\**\*.avi')        % check all, repair broken ones
%   recoverAvi(files, 'FrameRate', 2, 'FFmpeg', 'C:\ffmpeg\bin\ffmpeg.exe')
%
%   Such files start with zeros instead of the AVI header, but the video
%   frames (Motion JPEG, '00db' chunks) are all there. Each JPEG image is
%   cut out exactly (from its start to its end marker, nothing else) and
%   ffmpeg packs them into a new AVI WITHOUT re-encoding (no quality loss),
%   with the given frame rate. Same frames in the same order, so frame
%   numbers (e.g. SLEAP tracks) stay valid. The new file is
%   <name>_recovered.avi next to the original (or in 'OutDir'); the
%   original is not changed.
%   (Before Dec 2026 the whole file was handed to ffmpeg, which kept the
%   zero bytes in front of frame 1 and the AVI chunk bytes behind every
%   frame; Windows' decoder then read only frame 1. Remake such files with
%   'All', true.)
%
%   With a pattern or folder, every video is first opened with VideoReader;
%   only those that fail are repaired (use 'All', true to force).
%
%   Options
%     'FrameRate'   frames per second to write (default 2). The broken file
%                   has no header, so the rate must be given: use the rate of
%                   intact files of the same recording (or 'fps' in the sheet).
%     'FFmpeg'      path to ffmpeg.exe (default 'ffmpeg' = on the PATH)
%     'Suffix'      default '_recovered'
%     'All'         true: repair even files that open fine (default false)
%     'OutDir'      folder for the new files (default: next to the original)
%     'Check'       true (default): open each new file in MATLAB and read its
%                   first, second, middle and last frames. false: skip this
%                   (ffmpeg then only checks that every frame decodes).
%
%   Output R: table of file, status, frames, hours.
%   Afterwards point the sheet's 'videos' at the _recovered files (or
%   rename them), and use them before seeding.

    p = inputParser;
    p.addParameter('FrameRate', 2);
    p.addParameter('FFmpeg', 'ffmpeg');
    p.addParameter('Suffix', '_recovered');
    p.addParameter('All', false);
    p.addParameter('OutDir', '');
    p.addParameter('Check', true);
    p.parse(varargin{:});
    opt = p.Results;

    files = listFiles(src);
    files = files(~contains(lower(files), lower(opt.Suffix)));       % skip earlier results
    fprintf('%d video(s)\n', numel(files));
    st = strings(numel(files), 1); nf = nan(numel(files), 1); hr = nf; out = strings(numel(files), 1);
    for k = 1:numel(files)
        f = files{k};
        [d, n] = fileparts(f);
        if ~opt.All && opensFine(f)
            st(k) = "ok (not changed)"; continue
        end
        info = scanFile(f);
        if ~info.mjpeg
            st(k) = "not repairable: no JPEG frames found";
            fprintf('  %-50s %s\n', [n '.avi'], st(k)); continue
        end
        od = d; if ~isempty(opt.OutDir), od = char(opt.OutDir); end
        if ~exist(od, 'dir'), mkdir(od); end
        dst = fullfile(od, [n opt.Suffix '.avi']);
        if exist(dst, 'file') && (~opt.Check || opensFine(dst))   % done in an earlier run
            st(k) = "already recovered"; out(k) = string(dst);
            fprintf('  %-50s already recovered (%s)\n', [n '.avi'], dst); continue
        end
        fprintf('  %-50s cutting out the JPEG frames...\n', [n '.avi']);
        clean = [tempname(od) '.mjpeg'];
        nJ = writeCleanJpegs(f, clean);
        cmd = sprintf('"%s" -nostdin -hide_banner -loglevel error -y -f mjpeg -framerate %g -i "%s" -c:v copy -r %g "%s"', ...
                      opt.FFmpeg, opt.FrameRate, clean, opt.FrameRate, dst);
        fprintf('      packing the frames into %s with ffmpeg...\n', dst);
        [status, msg] = system(cmd);
        delete(clean);
        if status ~= 0 || ~exist(dst, 'file')
            st(k) = "ffmpeg failed: " + strtrim(string(msg));
            fprintf('  %-50s %s\n', [n '.avi'], st(k)); continue
        end
        if ~opt.Check
            fprintf('      checking with ffmpeg that every frame decodes...\n');
            [~, msg] = system(sprintf('"%s" -nostdin -v error -i "%s" -f null -', opt.FFmpeg, dst));
            msg = strtrim(msg);
            if isempty(msg), st(k) = "recovered (not opened in MATLAB)";
            else, st(k) = "recovered, but ffmpeg reports: " + string(msg(1:min(end, 300))); end
            out(k) = string(dst); nf(k) = nJ; hr(k) = nJ / opt.FrameRate / 3600;
            fprintf('  %-50s %s: %d frames\n', [n '.avi'], st(k), nJ);
            continue
        end
        fprintf('      checking that MATLAB can read it...\n');
        try
            v = VideoReader(dst);
            try, nf(k) = v.NumFrames; catch, nf(k) = round(v.Duration * v.FrameRate); end
            hr(k) = nf(k) / opt.FrameRate / 3600;
            for q = unique([1 2 round(nf(k) / 2) max(1, nf(k) - 1)])   % first, second, middle, last frames readable?
                read(v, q);
            end
            if nf(k) ~= nJ
                warning('recoverAvi:count', '%s: %d frames written, %d JPEG images found', dst, nf(k), nJ);
            end
            st(k) = "recovered"; out(k) = string(dst);
        catch err
            st(k) = "written, but MATLAB cannot read it: " + string(err.message);
        end
        fprintf('  %-50s %s: %d frames (%.2f h at %g frames/s; header said nothing, ~%d frames in the file)\n', ...
                [n '.avi'], st(k), nf(k), hr(k), opt.FrameRate, nJ);
    end
    R = table(string(files(:)), st, nf, hr, out, 'VariableNames', {'file', 'status', 'frames', 'hours', 'recoveredFile'});
end


% =========================================================================
function ok = opensFine(f)
% opens AND frames beyond the first can be read
    ok = false;
    try
        v = VideoReader(f);
        try, n = v.NumFrames; catch, n = round(v.Duration * v.FrameRate); end
        if n < 1, return; end
        read(v, min(2, n)); read(v, max(1, n - 1));
        ok = true;
    catch
    end
end


function n = writeCleanJpegs(src, dst)
% every JPEG image of src, exactly from FF D8 to FF D9, one after the other.
% One pass, file kept open; each frame read is capped (see below) so a
% damaged stretch (e.g. GB of zeros) cannot stall it. Progress every 10%.
    t0 = tic;
    pos = jpegFrames(src, 'positions'); n = numel(pos);
    fprintf('      %d JPEG images found (%.0f s)\n', n, toc(t0));
    if n == 0, error('recoverAvi:nojpeg', 'No JPEG images in %s', src); end
    cap = max(1e6, 4 * median(diff(pos(1:min(end, 1001)))));
    if ~isfinite(cap), cap = 20e6; end
    fi = fopen(src, 'r'); fo = fopen(dst, 'w');
    if fo < 0, fclose(fi); error('recoverAvi:write', 'Cannot write %s', dst); end
    cleanup = onCleanup(@() closeBoth(fi, fo));
    nextPct = 10; noEnd = 0; prev = [];
    for i = 1:n
        if i < n, len = min(pos(i + 1) - pos(i), cap); else, len = cap; end
        fseek(fi, pos(i), 'bof');
        b = fread(fi, len, '*uint8')';
        e = strfind(char(b), char([255 217]));
        if isempty(e)                    % cut-off frame (recording crashed): MATLAB's decoder hangs on it
            noEnd = noEnd + 1;
            if isempty(prev), b = []; else, b = prev; end   % use the previous frame: frame count unchanged
        else
            b = b(1:e(end) + 1);
        end
        if ~isempty(b), fwrite(fo, b, 'uint8'); prev = b; end
        if 100 * i / n >= nextPct
            fprintf('      %3d%% (%d of %d frames, %.0f s)\n', nextPct, i, n, toc(t0)); nextPct = nextPct + 10;
        end
    end
    if noEnd > 0
        fprintf('      note: %d cut-off frame(s) replaced by the previous frame (frame count unchanged)\n', noEnd);
    end
end


function closeBoth(a, b)
    try, fclose(a); catch, end
    try, fclose(b); catch, end
end


function info = scanFile(f)
% Is the file Motion JPEG? (count JPEG start markers in the first 50 MB)
    fid = fopen(f, 'r');
    raw = fread(fid, 50e6, '*uint8')'; fclose(fid);
    soi = strfind(char(raw), char([255 216 255]));
    info.mjpeg = numel(soi) >= 2;
    info.nJpeg = NaN;
    if info.mjpeg
        d = dir(f);
        info.nJpeg = round(d.bytes / median(diff(soi)));
    end
end


function files = listFiles(src)
    if iscell(src), files = src; return; end
    src = char(src);
    if exist(src, 'file') == 2, files = {src}; return; end
    if exist(src, 'dir'), src = fullfile(src, '*.avi'); end
    L = dir(src); L = L(~[L.isdir]);
    files = fullfile({L.folder}, {L.name});
end
