function E = playbackEvents(sampleFolder, videoFolder, logFile, varargin)
%PLAYBACKEVENTS  Event table (playbacks + matched control times) in video
%frame coordinates, for peri-event analysis of SLEAP tracks.
%
%   E = playbackEvents(sampleFolder, videoFolder, logFile)
%   E = playbackEvents(sampleFolder, videoFolder, '')      % no playbacks:
%                                                           % controls only
%   E = playbackEvents(..., 'Name', Value)
%
%   sampleFolder  sample TIFFs from the START and END of the recording,
%                 named ..._<frame number>.tif (used for timing)
%   videoFolder   the consecutive .avi files of the same recording (all
%                 frames incl. duplicates, in order)
%   logFile       playback log ("Sound at time hh:mm:ss.fff"), or ''
%
%   Steps
%   1. Timing: a straight line through (frame number, file time) of the
%      start and end samples gives the clock time of every frame. Valid
%      only if files were written at a steady rate (checked: within 0.5%
%      of 10 files/s).
%   2. Videos: frame counts of all videos give, for every recording frame,
%      the video file and the frame within it.
%   3. Check: the start and end sample TIFFs are located inside the
%      videos by image matching. Any offset found is applied (and, if the
%      start and end offsets differ, interpolated and added to the window).
%   4. Light phase: mean brightness of frames sampled through the whole
%      recording, split into light/dark by a two-cluster threshold.
%   5. Controls: random times without sound, >= 'MinDistanceMin' from any
%      playback and from each other, in the same light phase as the
%      playback they are matched to.
%
%   Options
%     'NControls'       controls per playback (default 3); with no log,
%                       the total number of controls (default 20)
%     'MinDistanceMin'  min. distance of controls to playbacks and to each
%                       other, minutes (default 10)
%     'EdgeMin'         keep events this far from the recording start/end,
%                       minutes (default 5)
%     'ClockOffset'     seconds added to log times (default 0, same PC)
%     'ExtraWindow'     extra uncertainty margin, seconds (default 0)
%     'TimeZone'        default 'Europe/Berlin'
%     'NominalFilesPerSec'  default 10
%     'Seed'            random seed for controls (default 1, reproducible)
%     'Verify'          locate sample TIFFs in videos (default true)
%     'OutCsv'          CSV file name (default: <session>_events.csv in
%                       the current folder; '' to skip)
%     'Html'            open the table in the browser for Confluence
%                       (default true)
%
%   Output: struct array, one element per event, fields
%     eventId, type ('playback'/'control'), number (playback no. or
%     control no.), matchedTo (playback no. a control belongs to),
%     clockTime, minutesIn, phase ('light'/'dark'), brightness,
%     globalFrame, video, frameInVideo, firstFrameInVideo,
%     lastFrameInVideo, windowHalfFrames
%   Frame numbers are 1-based and count ALL video frames (incl. duplicates),
%   i.e. the same frame index a frame has inside its .avi file.

    p = inputParser;
    p.addParameter('NControls', []);
    p.addParameter('MinDistanceMin', 10);
    p.addParameter('EdgeMin', 5);
    p.addParameter('ClockOffset', 0);
    p.addParameter('ExtraWindow', 0);
    p.addParameter('TimeZone', 'Europe/Berlin');
    p.addParameter('NominalFilesPerSec', 10);
    p.addParameter('Pattern', '*.tif*');
    p.addParameter('VideoPattern', '*.avi');
    p.addParameter('Seed', 1);
    p.addParameter('Verify', true);
    p.addParameter('OutCsv', 'auto');
    p.addParameter('Html', true);
    p.parse(varargin{:});
    opt = p.Results;
    hasLog = ~isempty(logFile);
    if isempty(opt.NControls)
        opt.NControls = ternary(hasLog, 3, 20);
    end
    sess = sessionName(sampleFolder);
    fprintf('\n===== %s =====\n', sess);

    % ---- 1. timing from sample TIFFs ------------------------------------
    S = sampleTiming(sampleFolder, opt);

    % ---- 2. videos --------------------------------------------------------
    vf = dir(fullfile(videoFolder, opt.VideoPattern));
    vf = vf(~[vf.isdir]);
    if isempty(vf)
        error('playbackEvents:videos', 'No %s files in %s', opt.VideoPattern, videoFolder);
    end
    vnames = {vf.name}';
    vnames = vnames(naturalOrder(vnames));
    nV = numel(vnames);
    vpaths = fullfile(videoFolder, vnames);
    nFr = zeros(nV, 1);
    for k = 1:nV
        nFr(k) = videoFrameCount(vpaths{k});
    end
    vStart = [1; cumsum(nFr(1:end - 1)) + 1];      % global frame of each video's frame 1
    nTot = sum(nFr);
    fprintf('  Videos: %d, frames per video: %s, total %d (%.2f h at %g/s)\n', nV, ...
            compactCounts(nFr), nTot, nTot / S.rate / 3600, S.rate);
    if S.numLast > nTot + 100
        warning('playbackEvents:short', ['Last sample frame (%d) is beyond the total ', ...
                'number of video frames (%d). Are all videos present?'], S.numLast, nTot);
    end

    % ---- 3. verify: locate sample TIFFs in the videos ---------------------
    % global video frame = file number + offset
    offStart = 0; offEnd = 0;
    if opt.Verify
        [offStart, cS] = locateSamples(S.startFiles, S.startNums, vpaths, vStart, nFr);
        [offEnd,   cE] = locateSamples(S.endFiles,   S.endNums,   vpaths, vStart, nFr);
        fprintf(['  Sample TIFFs found in videos: start offset %+d frames (match %.2f), ', ...
                 'end offset %+d frames (match %.2f)\n'], offStart, cS, offEnd, cE);
        if offStart ~= offEnd
            fprintf(['  NOTE: start and end offsets differ by %d frames (frames lost or ', ...
                     'added between videos?);\n        offsets are interpolated and the ', ...
                     'difference/2 is added to the window.\n'], offEnd - offStart);
        end
    end
    offAt = @(fileNum) offStart + (offEnd - offStart) * ...
            min(max((fileNum - S.numFirst) / max(S.numLast - S.numFirst, 1), 0), 1);
    interpErr = abs(offEnd - offStart) / 2;

    % ---- 4. light phase from brightness ------------------------------------
    nB = 400;
    gB = unique(round(linspace(1, nTot, nB)))';
    bB = nan(size(gB));
    for i = 1:numel(gB)
        bB(i) = frameBrightness(vpaths, vStart, nFr, gB(i));
    end
    thr = twoClusterThreshold(bB);
    fprintf('  Brightness: dark ~%.0f, light ~%.0f, threshold %.0f\n', ...
            median(bB(bB < thr)), median(bB(bB >= thr)), thr);
    phaseAt = @(g) interp1(gB, double(bB >= thr), g, 'nearest', 'extrap');

    % ---- playbacks -----------------------------------------------------------
    half = S.halfQ + opt.ExtraWindow;               % seconds
    halfFrames = ceil(half * S.rate + interpErr);
    E = emptyEvents();
    if hasLog
        logLocal = readLog(logFile, S.startLocal);
        for k = 1:numel(logLocal)
            tU = local2utc(logLocal(k), opt.TimeZone) + opt.ClockOffset;
            fileNum = (tU - S.shift - S.a) / S.b;
            g = round(fileNum + offAt(fileNum));
            E(end + 1) = makeEvent('playback', k, k, logLocal(k), tU, g, halfFrames, ...
                                   S, vnames, vStart, nFr, vpaths, thr); %#ok<AGROW>
        end
        fprintf('  Playbacks: %d (%d light, %d dark)\n', numel(E), ...
                sum(strcmp({E.phase}, 'light')), sum(strcmp({E.phase}, 'dark')));
        out = ~[E.inVideo];
        if any(out)
            warning('playbackEvents:outside', ['%d playback(s) fall outside the videos ', ...
                    '(log for a different night? clock offset?).'], sum(out));
        end
    end

    % ---- 5. controls ------------------------------------------------------------
    setSeed(opt.Seed);
    gMin = max(1, round(opt.EdgeMin * 60 * S.rate));
    gMax = nTot - round(opt.EdgeMin * 60 * S.rate);
    minDist = opt.MinDistanceMin * 60 * S.rate;
    taken = [E([E.inVideo]).globalFrame];
    if hasLog
        targets = {};
        for k = find([E.inVideo])
            targets = [targets, repmat({{k, E(k).phase}}, 1, opt.NControls)]; %#ok<AGROW>
        end
    else
        targets = repmat({{NaN, ''}}, 1, opt.NControls);
    end
    nC = 0; nFail = 0;
    for j = 1:numel(targets)
        pbNo = targets{j}{1}; ph = targets{j}{2};
        ok = false;
        for attempt = 1:5000
            g = round(gMin + rand * (gMax - gMin));
            if ~isempty(taken) && min(abs(taken - g)) < minDist, continue; end
            if ~isempty(ph) && ~strcmp(phaseName(phaseAt(g)), ph), continue; end
            ok = true; break
        end
        if ~ok
            nFail = nFail + 1; continue
        end
        fileNum = g - offAt(g);
        tU = S.a + S.b * fileNum + S.shift;
        nC = nC + 1;
        ev = makeEvent('control', nC, pbNo, utc2local(tU, opt.TimeZone), tU, g, ...
                       halfFrames, S, vnames, vStart, nFr, vpaths, thr);
        if ~isempty(ph) && ~strcmp(ev.phase, ph)   % exact check on the frame itself
            nC = nC - 1; nFail = nFail + 1; continue
        end
        E(end + 1) = ev; %#ok<AGROW>
        taken(end + 1) = g; %#ok<AGROW>
    end
    fprintf('  Controls: %d placed', nC);
    if nFail, fprintf(' (%d could not be placed with these constraints)', nFail); end
    fprintf('\n');

    % sort by time, number events
    [~, o] = sort([E.globalFrame]);
    E = E(o);
    c = 0;
    for k = 1:numel(E)
        E(k).eventId = k;
        if strcmp(E(k).type, 'control'), c = c + 1; E(k).number = c; end
    end
    E = rmfield(E, 'inVideo');

    % ---- report / save -----------------------------------------------------------
    printEvents(E);
    if strcmp(opt.OutCsv, 'auto')
        opt.OutCsv = [sess, '_events.csv'];
    end
    if ~isempty(opt.OutCsv)
        writeCsv(E, opt.OutCsv);
        fprintf('  Saved %s\n', opt.OutCsv);
    end
    if opt.Html
        writeHtml(E, sess);
    end
end


% =========================================================================
% timing
% =========================================================================
function S = sampleTiming(folder, opt)
    files = dir(fullfile(folder, opt.Pattern));
    files = files(~[files.isdir]);
    n = numel(files);
    if n < 10
        error('playbackEvents:files', 'Only %d sample files in %s', n, folder);
    end
    names = {files.name}';
    num = lastNumbers(names);
    t = nan(n, 1);
    for i = 1:n
        t(i) = double(javaObject('java.io.File', fullfile(folder, names{i})).lastModified()) / 1000;
    end
    [num, o] = sort(num); t = t(o); names = names(o);
    X = [ones(n, 1), num];
    c = X \ t;
    res = t - X * c;
    S.a = c(1); S.b = c(2); S.rate = 1 / c(2);
    fitSE = sqrt(sum(res .^ 2) / (n - 2) / n);
    wholeSec = all(abs(t - round(t)) < 1e-6);
    % whole-second stamps: truncated or rounded -> true time = line + [0, 0.5] s
    if wholeSec
        S.shift = 0.25; S.halfQ = 0.25 + max(0.05, 3 * fitSE);
    else
        S.shift = 0;    S.halfQ = max(0.05, 2 * std(res) + 3 * fitSE);
    end
    S.numFirst = num(1); S.numLast = num(end);
    S.startLocal = utc2local(S.a + S.b * num(1) + S.shift, opt.TimeZone);

    % split into start and end blocks at the largest gap in frame numbers
    [~, gi] = max(diff(num));
    S.startFiles = fullfile(folder, names(1:gi));   S.startNums = num(1:gi);
    S.endFiles   = fullfile(folder, names(gi + 1:end)); S.endNums = num(gi + 1:end);

    fprintf('  Samples: frames %d-%d, file rate %.4f files/s, timing +/- %.2f s\n', ...
            num(1), num(end), S.rate, S.halfQ);
    fprintf('  First frame at %s\n', datestr(S.startLocal, 'yyyy-mm-dd HH:MM:SS'));
    if abs(S.rate / opt.NominalFilesPerSec - 1) > 0.005
        warning('playbackEvents:rate', ['File rate %.3f differs from %g by >0.5%%: the ', ...
                'camera slowed down somewhere; frame times between the sample blocks are ', ...
                'NOT reliable for this recording.'], S.rate, opt.NominalFilesPerSec);
    end
    tok = regexp(folder, '(\d{8})_(\d{2})-(\d{2})', 'tokens');
    if ~isempty(tok)
        tk = tok{end};
        nameTime = datenum(tk{1}, 'yyyymmdd') + str2double(tk{2}) / 24 + str2double(tk{3}) / 1440;
        dmin = (S.startLocal - nameTime) * 1440;
        if dmin < -1 || dmin > 30
            warning('playbackEvents:tz', ['First frame time differs from the folder-name ', ...
                    'time by %.0f min: check time zone / clock.'], dmin);
        end
    end
end


function logLocal = readLog(logFile, startLocal)
    txt = fileread(logFile);
    tk = regexp(txt, 'Sound at time\s+(\d{1,2}):(\d{2}):(\d{2}(?:\.\d+)?)', 'tokens');
    if isempty(tk)
        error('playbackEvents:log', 'No "Sound at time hh:mm:ss" lines in %s', logFile);
    end
    logLocal = nan(numel(tk), 1);
    day = floor(startLocal);
    prev = startLocal - 1 / 24;
    for k = 1:numel(tk)
        tod = (str2double(tk{k}{1}) + str2double(tk{k}{2}) / 60 + ...
               str2double(tk{k}{3}) / 3600) / 24;
        cand = day + tod;
        while cand < prev, day = day + 1; cand = day + tod; end
        logLocal(k) = cand; prev = cand;
    end
end


% =========================================================================
% events
% =========================================================================
function E = emptyEvents()
    E = struct('eventId', {}, 'type', {}, 'number', {}, 'matchedTo', {}, ...
               'clockTime', {}, 'minutesIn', {}, 'phase', {}, 'brightness', {}, ...
               'globalFrame', {}, 'video', {}, 'frameInVideo', {}, ...
               'firstFrameInVideo', {}, 'lastFrameInVideo', {}, ...
               'windowHalfFrames', {}, 'inVideo', {});
end


function ev = makeEvent(type, number, matchedTo, tLocal, tU, g, halfFrames, ...
                        S, vnames, vStart, nFr, vpaths, thr)
    ev = emptyEvents();
    ev(1).eventId = 0;
    ev.type = type;
    ev.number = number;
    ev.matchedTo = matchedTo;
    ev.clockTime = datestr(tLocal, 'yyyy-mm-dd HH:MM:SS.FFF');
    ev.minutesIn = (tU - (S.a + S.b * S.numFirst + S.shift)) / 60;
    ev.globalFrame = g;
    ev.windowHalfFrames = halfFrames;
    nTot = vStart(end) + nFr(end) - 1;
    ev.inVideo = g >= 1 && g <= nTot;
    if ev.inVideo
        k = find(vStart <= g, 1, 'last');
        ev.video = vnames{k};
        ev.frameInVideo = g - vStart(k) + 1;
        ev.firstFrameInVideo = ev.frameInVideo - halfFrames;   % may be <1 or >nFr
        ev.lastFrameInVideo  = ev.frameInVideo + halfFrames;   % at a video boundary
        ev.brightness = frameBrightness(vpaths, vStart, nFr, g);
        ev.phase = phaseName(ev.brightness >= thr);
    else
        ev.video = ''; ev.frameInVideo = NaN; ev.firstFrameInVideo = NaN;
        ev.lastFrameInVideo = NaN; ev.brightness = NaN; ev.phase = 'n/a';
    end
end


function s = phaseName(isLight)
    if isLight, s = 'light'; else, s = 'dark'; end
end


% =========================================================================
% video access (MATLAB VideoReader; also works with Octave's video package)
% =========================================================================
function n = videoFrameCount(path)
    v = VideoReader(path);
    try
        n = v.NumFrames;            % MATLAB
    catch
        n = v.NumberOfFrames;       % Octave
    end
end


function F = readFrames(path, i1, i2)
% Frames i1..i2 (1-based) of one video, as grayscale double, H x W x N.
    v = VideoReader(path);
    try
        raw = read(v, [i1 i2]);               % frame-exact (MATLAB)
        F = zeros(size(raw, 1), size(raw, 2), size(raw, 4));
        for i = 1:size(raw, 4)
            F(:, :, i) = toGray(raw(:, :, :, i));
        end
    catch
        % fallback (e.g. Octave): seek by time; may be inexact
        v.CurrentTime = (i1 - 1) / v.FrameRate;
        for i = i1:i2
            f = readFrame(v);
            if i == i1, F = zeros(size(f, 1), size(f, 2), i2 - i1 + 1); end
            F(:, :, i - i1 + 1) = toGray(f);
        end
    end
end


function b = frameBrightness(vpaths, vStart, nFr, g)
    k = find(vStart <= g, 1, 'last');
    i = min(g - vStart(k) + 1, nFr(k));
    f = readFrames(vpaths{k}, i, i);
    b = mean(f(:));
end


function g = toGray(f)
    f = double(f);
    if size(f, 3) == 3
        g = 0.299 * f(:, :, 1) + 0.587 * f(:, :, 2) + 0.114 * f(:, :, 3);
    else
        g = f(:, :, 1);
    end
end


function [off, score] = locateSamples(files, nums, vpaths, vStart, nFr)
% Find offset d such that sample TIFF with file number m equals global video
% frame m + d. Compares the whole block (image changes every ~5 frames make
% the alignment unique). score = correlation of the best match (1 = same).
    search = 60;
    nTot = vStart(end) + nFr(end) - 1;
    img = [];
    for i = 1:numel(files)
        im = toGray(imread(files{i}));
        if isempty(img), img = zeros(size(im, 1), size(im, 2), numel(files)); end
        img(:, :, i) = im;
    end
    g1 = max(1, nums(1) - search);
    g2 = min(nTot, nums(end) + search);
    V = readGlobal(vpaths, vStart, nFr, g1, g2);
    % resize samples to video size if needed (nearest neighbour)
    if size(img, 1) ~= size(V, 1) || size(img, 2) ~= size(V, 2)
        ri = round(linspace(1, size(img, 1), size(V, 1)));
        ci = round(linspace(1, size(img, 2), size(V, 2)));
        img = img(ri, ci, :);
    end
    ds = -search:search;
    cost = inf(size(ds));
    minOverlap = max(10, ceil(0.6 * numel(nums)));   % samples may run past the video end
    for j = 1:numel(ds)
        idx = nums + ds(j) - g1 + 1;
        ok = idx >= 1 & idx <= size(V, 3);
        if sum(ok) < minOverlap, continue; end
        d = V(:, :, idx(ok)) - img(:, :, ok);
        cost(j) = mean(abs(d(:)));
    end
    [~, jb] = min(cost);
    off = ds(jb);
    idx = nums + off - g1 + 1;
    ok = idx >= 1 & idx <= size(V, 3);
    a = img(:, :, ok); a = a(:); bb = V(:, :, idx(ok)); bb = bb(:);
    if sum(~ok) > 0
        fprintf('  (%d sample frame(s) lie beyond the videos)\n', sum(~ok));
    end
    cc = corrcoef(a, bb);
    score = cc(1, 2);
    if score < 0.9
        warning('playbackEvents:match', ['Sample TIFFs match the video only weakly ', ...
                '(r = %.2f). Check that sample folder and videos belong together.'], score);
    end
end


function V = readGlobal(vpaths, vStart, nFr, g1, g2)
% Global frames g1..g2 across video boundaries.
    V = [];
    g = g1;
    while g <= g2
        k = find(vStart <= g, 1, 'last');
        i1 = g - vStart(k) + 1;
        i2 = min(nFr(k), g2 - vStart(k) + 1);
        V = cat(3, V, readFrames(vpaths{k}, i1, i2));
        g = vStart(k) + i2;
    end
end


% =========================================================================
% helpers
% =========================================================================
function thr = twoClusterThreshold(x)
% Threshold between two brightness clusters (1-D k-means).
    x = x(isfinite(x));
    thr = (min(x) + max(x)) / 2;
    for it = 1:50
        lo = x(x < thr); hi = x(x >= thr);
        if isempty(lo) || isempty(hi), break; end
        t2 = (mean(lo) + mean(hi)) / 2;
        if abs(t2 - thr) < 1e-6, break; end
        thr = t2;
    end
end


function setSeed(s)
    if exist('rng', 'file') || exist('rng', 'builtin')
        rng(s, 'twister');
    else
        rand('seed', s); %#ok<RAND>
    end
end


function nums = lastNumbers(names)
    nums = nan(numel(names), 1);
    for i = 1:numel(names)
        [~, base] = fileparts(names{i});
        tok = regexp(base, '\d+', 'match');
        if ~isempty(tok), nums(i) = str2double(tok{end}); end
    end
end


function order = naturalOrder(names)
    nums = lastNumbers(names);
    if any(isnan(nums)) || numel(unique(nums)) < numel(nums)
        [~, order] = sort(names);
    else
        [~, order] = sort(nums);
    end
end


function s = compactCounts(n)
    [u, ~, j] = unique(n);
    parts = cell(1, numel(u));
    for k = 1:numel(u)
        parts{k} = sprintf('%d x %d', sum(j == k), u(k));
    end
    s = strjoin(parts, ', ');
end


function s = sessionName(folder)
    parts = regexp(folder, '[\\/]', 'split');
    parts = parts(~cellfun(@isempty, parts));
    s = parts{end};
    if numel(parts) > 1 && any(strcmpi(s, {'raw', 'tif', 'tiff', 'frames', 'images', 'samples'}))
        s = parts{end - 1};
    end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function dn = utc2local(tPosix, tz)
    zone = javaMethod('getTimeZone', 'java.util.TimeZone', tz);
    offMs = double(zone.getOffset(round(tPosix * 1000)));
    dn = datenum(1970, 1, 1) + (tPosix + offMs / 1000) / 86400;
end


function tPosix = local2utc(dn, tz)
    zone = javaMethod('getTimeZone', 'java.util.TimeZone', tz);
    guess = (dn - datenum(1970, 1, 1)) * 86400;
    tPosix = guess - double(zone.getOffset(round(guess * 1000))) / 1000;
    tPosix = guess - double(zone.getOffset(round(tPosix * 1000))) / 1000;
end


% =========================================================================
% output
% =========================================================================
function [hdr, rows] = eventRows(E)
    hdr = {'Event', 'Type', 'No.', 'Matched to', 'Clock time', 'Min in', 'Phase', ...
           'Video', 'Frame in video', 'Window first', 'Window last', 'Global frame'};
    rows = cell(numel(E), numel(hdr));
    for k = 1:numel(E)
        e = E(k);
        m = '';
        if strcmp(e.type, 'control') && isfinite(e.matchedTo)
            m = sprintf('%d', e.matchedTo);
        end
        rows(k, :) = {sprintf('%d', e.eventId), e.type, sprintf('%d', e.number), m, ...
                      e.clockTime, sprintf('%.1f', e.minutesIn), e.phase, e.video, ...
                      sprintf('%d', e.frameInVideo), sprintf('%d', e.firstFrameInVideo), ...
                      sprintf('%d', e.lastFrameInVideo), sprintf('%d', e.globalFrame)};
    end
end


function printEvents(E)
    [hdr, rows] = eventRows(E);
    w = max([cellfun(@numel, hdr); cellfun(@numel, rows)], [], 1);
    fmt = ['  ', strjoin(arrayfun(@(x) sprintf('%%-%ds', x), w, 'UniformOutput', false), '  '), '\n'];
    fprintf('\n'); fprintf(fmt, hdr{:});
    for k = 1:size(rows, 1), fprintf(fmt, rows{k, :}); end
end


function writeCsv(E, file)
    [hdr, rows] = eventRows(E);
    fid = fopen(file, 'w');
    fprintf(fid, '%s\n', strjoin(hdr, ','));
    for k = 1:size(rows, 1), fprintf(fid, '%s\n', strjoin(rows(k, :), ',')); end
    fclose(fid);
end


function writeHtml(E, sess)
    [hdr, rows] = eventRows(E);
    nl = sprintf('\n');
    txt = ['<!DOCTYPE html><html><head><meta charset="utf-8"><title>', sess, ...
           ' events</title><style>body{font-family:sans-serif;margin:24px}', ...
           'table{border-collapse:collapse}th,td{border:1px solid #999;padding:3px 7px}', ...
           'th{background:#eee}tr.playback td{background:#fff3d6}</style></head><body>', nl, ...
           '<h3>', sess, '</h3>', nl, '<table><tr><th>', strjoin(hdr, '</th><th>'), ...
           '</th></tr>', nl];
    for k = 1:size(rows, 1)
        txt = [txt, '<tr class="', E(k).type, '"><td>', strjoin(rows(k, :), '</td><td>'), ...
               '</td></tr>', nl]; %#ok<AGROW>
    end
    txt = [txt, '</table></body></html>', nl];
    f = fullfile(tempdir, [sess, '_events.html']);
    fid = fopen(f, 'w', 'n', 'UTF-8'); fwrite(fid, txt, 'char'); fclose(fid);
    fprintf('  Table for Confluence: %s\n', f);
    try
        web(['file:///', strrep(f, '\', '/')], '-browser');
    catch
    end
end
