function E = estimateVideoStarts(src, varargin)
%ESTIMATEVIDEOSTARTS  Putative start time of every video from the time its
%file was last written (= when recording of that video stopped) minus its
%duration, checked against the light switches seen in the images.
%
%   E = estimateVideoStarts('G:\Tadpoles\5Tadpoles_Grp2\Videos', 'FrameRate', 2)
%   E = estimateVideoStarts('G:\...\*_2fps_*.avi', 'FrameRate', 2, 'OutFile', 'starts_5-2.xlsx')
%   E = estimateVideoStarts(src, 'FrameRate', 2, 'ApplySwitchOffset', true)
%
%   For each video (natural order, as in the sheet):
%     end   = the file's "last modified" time
%     start = end - frames / FrameRate
%   Checks:
%     - gap between the end of one video and the start of the next (should be
%       a few seconds if recording ran continuously)
%     - if a video contains a light switch (brightness sampled every
%       'SampleSec' s), the start that puts the switch exactly at the
%       scheduled time (lights off 'LightsOff', on 'LightsOn'). The
%       difference to the file-time estimate shows a clock offset (e.g. 60
%       min = summer time) or a wrong frame rate.
%     - file times that are much closer together than the videos are long
%       mean the files were copied and the times are copy times: then only
%       the switches can date the videos.
%   Output: an .xlsx with columns video and start (the format runSessions
%   reads with 'VideoStarts'), plus the checks. Start times are your
%   computer's local time.
%
%   Options
%     'FrameRate'   real frames/s (default: from the file header)
%     'LightsOff', 'LightsOn'  schedule (default '20:38', '08:31')
%     'SampleSec'   brightness sampling for switches (default 60)
%     'CheckSwitches'  default true (reads frames: takes a while)
%     'ApplySwitchOffset'  true: shift all file-time starts by the median
%                   difference found at the switches (default false)
%     'OutFile'     default video_starts_estimated.xlsx in the video folder
%     'ShiftHours'  added to all file times (default 0). Use it when the
%                   recording PC's clock/time zone was off: the report compares
%                   each start with the time in the file name (yyyymmdd_HH-MM)
%                   and suggests the shift if they differ by whole hours.
%     'TimesFrom'   folder or pattern of the ORIGINAL recordings (e.g. the
%                   Matrox files MATLAB cannot open): their file times are
%                   used, the frames and images come from the videos in src
%                   (e.g. the *_recovered.avi copies, whose file times are only
%                   when they were made). Matched by name, ignoring endings
%                   such as _recovered / _corrupt / _edit; otherwise by order
%                   if the numbers agree. The matching is printed: check it.
%   Videos MATLAB cannot open are not a problem for the start times: their
%   frames are counted directly in the file (one JPEG start marker per frame;
%   Matrox recordings are Motion JPEG). Only the light-switch check needs
%   readable videos.
%
%   Typical use for recordings that had to be recovered:
%     estimateVideoStarts('G:\...\*_recovered.avi', 'FrameRate', 2, 'TimesFrom', 'G:\...\originals')

    p = inputParser;
    p.addParameter('FrameRate', []);
    p.addParameter('LightsOff', '20:38');
    p.addParameter('LightsOn', '08:31');
    p.addParameter('SampleSec', 60);
    p.addParameter('CheckSwitches', true);
    p.addParameter('ApplySwitchOffset', false);
    p.addParameter('OutFile', '');
    p.addParameter('TimesFrom', '');
    p.addParameter('ShiftHours', 0);
    p.parse(varargin{:});
    opt = p.Results;

    L = aviDir(src);
    if isempty(L), error('estimateVideoStarts:none', 'No videos found for %s', char(src)); end
    vids = fullfile({L.folder}, {L.name}); n = numel(vids);
    offH = clockH(opt.LightsOff); onH = clockH(opt.LightsOn);
    fprintf('%d videos\n', n);
    % file times: from the videos themselves or from the matching originals
    timeFile = vids;
    if ~isempty(opt.TimesFrom)
        R = aviDir(opt.TimesFrom);
        if ~isempty(R)                                 % only originals: no repaired copies stored there
            R = R(cellfun(@isempty, regexpi({R.name}, '_recovered|_edit|_fixed|_repaired', 'once')));
        end
        if isempty(R), error('estimateVideoStarts:orig', 'No originals found for %s', char(opt.TimesFrom)); end
        rk = cellfun(@baseKey, {R.name}, 'UniformOutput', false);
        vk = cellfun(@baseKey, {L.name}, 'UniformOutput', false);
        [ok, loc] = ismember(vk, rk);
        if ~all(ok) && numel(R) == n
            fprintf('  %d video(s) not matched by name: matching by order instead (same number of files).\n', sum(~ok));
            loc = 1:n; ok = true(1, n);
        end
        if ~all(ok)
            error('estimateVideoStarts:match', 'No original found for %s (and the numbers of files differ).', ...
                  L(find(~ok, 1)).name);
        end
        timeFile = fullfile({R(loc).folder}, {R(loc).name});
        [u, ~, ic] = unique(loc);
        for j = find(accumarray(ic(:), 1)' > 1)
            fprintf(['  WARNING: %s are copies of the same original %s and will get the same start:\n', ...
                     '           keep only the one you analyse.\n'], strjoin({L(ic == j).name}, ' and '), R(u(j)).name);
        end
        fprintf('  file times taken from the originals:\n');
        for k = 1:n, fprintf('    %-40s <- %s\n', L(k).name, R(loc(k)).name); end
    end
    nF = zeros(n, 1); fps = nF; mt = nF; dur = nF; readable = true(n, 1);
    for k = 1:n
        d = dir(timeFile{k}); mt(k) = d.datenum;
        try
            nF(k) = videoFrames(vids{k});
        catch
            nF(k) = 0;
        end
        if nF(k) == 0                                  % MATLAB cannot open it: count the frames in the file
            readable(k) = false;
            nF(k) = countJpegFrames(vids{k}); src = L(k).name;
            if nF(k) == 0 && ~strcmp(timeFile{k}, vids{k})   % try the original recording
                nF(k) = countJpegFrames(timeFile{k}); [~, a, b] = fileparts(timeFile{k}); src = [a b];
            end
            if nF(k) > 0
                fprintf('  %s cannot be opened: %d frames counted in %s\n', L(k).name, nF(k), src);
            else
                fprintf('  %s: no frames could be counted (not Motion JPEG?) -> start left empty\n', L(k).name);
            end
        end
        if isempty(opt.FrameRate)
            if ~readable(k), error('estimateVideoStarts:fps', 'Give ''FrameRate'' (%s cannot be opened).', L(k).name); end
            v = VideoReader(vids{k}); fps(k) = v.FrameRate;
        else
            fps(k) = opt.FrameRate;
        end
        dur(k) = nF(k) / fps(k);
        if nF(k) == 0, dur(k) = NaN; end
    end
    if opt.ShiftHours ~= 0
        mt = mt + opt.ShiftHours / 24;
        fprintf('  file times shifted by %+g h\n', opt.ShiftHours);
    end
    st = mt - dur / 86400;
    % time in the file name (yyyymmdd_HH-MM), if any, for comparison
    nameT = nan(n, 1);
    for k = 1:n
        tok = regexp(L(k).name, '(\d{8})_(\d{2})-(\d{2})', 'tokens', 'once');
        if ~isempty(tok)
            nameT(k) = datenum(tok{1}, 'yyyymmdd') + str2double(tok{2}) / 24 + str2double(tok{3}) / 1440;
        end
    end
    vsName = (st - nameT) * 1440;                                     % min
    gap = [NaN; (st(2:end) - mt(1:end - 1)) * 1440];
    gap(isnan(gap)) = NaN;             % min between end of k-1 and start of k

    % copied files? file times much closer together than the videos are long
    dmt = diff(mt) * 86400;
    copied = n > 2 && median(dmt) < 0.5 * median(dur(2:end));
    if copied
        fprintf(['WARNING: the files'' times are only %.0f s apart (median), but the videos last %.0f min:\n', ...
                 '  these are probably copy times, not recording times. Use the light switches below.\n'], ...
                median(dmt), median(dur) / 60);
    end

    % light switches inside the videos
    swType = repmat({''}, n, 1); swAtH = nan(n, 1); stSw = nan(n, 1); diffMin = nan(n, 1);
    if opt.CheckSwitches
        fprintf('Looking for light switches (brightness every %g s)...\n', opt.SampleSec);
        for k = 1:n
            if ~readable(k), continue; end
            [typ, atS] = findSwitch(vids{k}, nF(k), fps(k), opt.SampleSec);
            if isempty(typ), continue; end
            swType{k} = typ; swAtH(k) = atS / 3600;
            sched = ternary(strcmp(typ, 'lights-off'), offH, onH);
            tSw = st(k) + atS / 86400;                                 % file-time estimate of the switch
            day = floor(tSw); cand = day + [-1 0 1] + sched / 24;      % scheduled switch nearest to it
            [~, j] = min(abs(cand - tSw));
            stSw(k) = cand(j) - atS / 86400;
            diffMin(k) = (stSw(k) - st(k)) * 1440;
        end
    end

    % report
    fprintf('\n  %-40s %7s %8s %-19s %-19s %8s  %s\n', 'video', 'frames', 'hours', 'file written (end)', ...
            'start (estimated)', 'gap min', 'light switch -> start from it (difference)');
    for k = 1:n
        swTxt = '';
        if ~isempty(swType{k})
            swTxt = sprintf('%s at %.2f h -> %s (%+.0f min)', swType{k}, swAtH(k), datestr(stSw(k), 'dd-mmm HH:MM:SS'), diffMin(k));
        end
        fprintf('  %-40s %7d %8.2f %-19s %-19s %8s  %s\n', L(k).name, nF(k), dur(k) / 3600, ...
                datestr(mt(k), 'yyyy-mm-dd HH:MM:SS'), dtTxt(st(k)), numTxt(gap(k)), swTxt);
    end
    dm = diffMin(isfinite(diffMin));
    if ~isempty(dm)
        fprintf('\n  Switches found in %d video(s): file-time starts differ from the switch-based ones by %s min\n', ...
                numel(dm), strjoin(arrayfun(@(x) sprintf('%+.0f', x), dm, 'UniformOutput', false), ', '));
        if max(dm) - min(dm) <= 10
            fprintf('  -> consistent: the file times are off by about %+.0f min', median(dm));
            if abs(median(dm)) < 5, fprintf(' (i.e. they fit the schedule)'); end
            fprintf('\n');
        else
            fprintf(['  -> NOT consistent: the offset differs between videos (a wrong frame rate makes it grow ', ...
                     'with time; copied files make the file times meaningless). Check these videos.\n']);
        end
    else
        fprintf('\n  No light switch found inside the videos: the file times cannot be checked.\n');
    end
    d = vsName(isfinite(vsName));
    if ~isempty(d)
        md = median(d); good = abs(d - md) <= 3;
        fprintf('\n  Start minus the time in the file name: median %+.1f min (%d of %d videos within 3 min of it)\n', ...
                md, sum(good), numel(d));
        far = find(isfinite(vsName) & abs(vsName - md) > 3);
        if ~isempty(far)
            fprintf('  Not fitting: %s\n', strjoin(arrayfun(@(k) sprintf('%s (%+.0f min)', L(k).name, vsName(k) - md), ...
                    far(:)', 'UniformOutput', false), ', '));
        end
        if abs(md) > 30 && abs(md / 60 - round(md / 60)) < 0.05 && mean(good) >= 0.6
            fprintf(['  -> the file times are %+d h from the names: a clock/time-zone setting on the recording PC.\n', ...
                     '     If the names are the real local times, rerun with ''ShiftHours'', %d\n'], round(md / 60), -round(md / 60));
        end
    end
    bigGap = find(abs(gap) > 2);
    if ~isempty(bigGap)
        fprintf('  Gaps or overlaps of more than 2 min between consecutive videos: %s\n', ...
                strjoin(arrayfun(@(k) sprintf('%s (%+.0f min)', L(k).name, gap(k)), bigGap(:)', 'UniformOutput', false), ', '));
        fprintf('  (a gap = recording paused, or a new session; an overlap = wrong frame rate or file times)\n');
    end

    start = st;
    if opt.ApplySwitchOffset && ~isempty(dm)
        start = st + median(dm) / 1440;
        fprintf('  Starts shifted by %+.0f min (median switch difference).\n', median(dm));
    end
    stTxt = repmat({''}, n, 1);
    for k = find(~isnan(start(:)'))
        stTxt{k} = datestr(start(k), 'yyyy-mm-dd HH:MM:SS');
    end
    E = table({L.name}', stTxt, nF, dur / 3600, ...
              cellstr(datestr(mt, 'yyyy-mm-dd HH:MM:SS')), gap, round(10 * vsName) / 10, swType, swAtH, diffMin, ...
              'VariableNames', {'video', 'start', 'frames', 'hours', 'fileWritten', 'gapMinToPrevious', ...
                                'startMinusNameMin', 'lightSwitch', 'switchAtHours', 'switchDifferenceMin'});
    out = opt.OutFile;
    if isempty(out), out = fullfile(L(1).folder, 'video_starts_estimated.xlsx'); end
    try
        writetable(E, out);
        fprintf('\nSaved %s (columns video and start: use it with runSessions(..., ''VideoStarts'', that file))\n', out);
    catch err
        fprintf('\nCould not write %s: %s\n', out, err.message);
    end
end


% =========================================================================
function k = baseKey(name)
% file name without extension and without endings added by recovery/editing
    [~, k] = fileparts(name); k = lower(k);
    prev = '';
    while ~strcmp(prev, k)
        prev = k; k = regexprep(k, '[_-](recovered|corrupt|edit|edited|fixed|repaired|copy)$', '');
    end
end


function n = countJpegFrames(file)
% Motion JPEG: every frame starts with FF D8 FF, which cannot occur inside
% JPEG image data (FF there is always followed by 00 or a marker). Read in
% 64-MB chunks, keeping 2 bytes of overlap.
    fid = fopen(file, 'r'); n = 0; tail = uint8([]);
    while true
        c = fread(fid, 64e6, '*uint8')';
        if isempty(c), break; end
        buf = [tail, c];
        n = n + numel(strfind(char(buf), char([255 216 255])));
        tail = buf(max(1, end - 1):end);
        if numel(c) < 64e6, break; end
    end
    fclose(fid);
end


function [typ, atS] = findSwitch(file, nF, fps, sampleSec)
% a sustained brightness change of >= 25% inside the video (5 samples each side)
    typ = ''; atS = NaN;
    step = max(1, round(sampleSec * fps)); idx = 1:step:nF;
    if numel(idx) < 12, return; end
    b = zeros(size(idx));
    for j = 1:numel(idx)
        f = double(readFrameSafe(file, idx(j))); f = f(:, :, 1); b(j) = median(f(:));
    end
    best = 0; bj = 0;
    for j = 6:numel(b) - 5
        lo = median(b(j - 5:j - 1)); hi = median(b(j:j + 4));
        r = max(lo, hi) / max(min(lo, hi), 1);
        if r > best, best = r; bj = j; end
    end
    if best < 1.25, return; end
    % refine within the step: binary search between the two samples
    a = idx(bj - 1); c = idx(bj); before = median(b(bj - 5:bj - 1)); after = median(b(bj:bj + 4));
    mid0 = (before + after) / 2;
    while c - a > max(1, round(fps))
        m = round((a + c) / 2);
        f = double(readFrameSafe(file, m)); f = f(:, :, 1); v = median(f(:));
        if (v > mid0) == (before > mid0), a = m; else, c = m; end
    end
    atS = (c - 1) / fps;
    typ = ternary(after < before, 'lights-off', 'lights-on');
end


function h = clockH(s)
    x = sscanf(strrep(char(s), '.', ':'), '%d:%d:%d'); x(end + 1:3) = 0;
    h = x(1) + x(2) / 60 + x(3) / 3600;
end


function s = numTxt(x)
    if isnan(x), s = '-'; else, s = sprintf('%+.1f', x); end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function t = dtTxt(d)
    if isnan(d), t = '(unknown)'; else, t = datestr(d, 'yyyy-mm-dd HH:MM:SS'); end
end
