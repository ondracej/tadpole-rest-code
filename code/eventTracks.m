function W = eventTracks(E, h5Folder, keptFolder, varargin)
%EVENTTRACKS  Cut SLEAP tracks into windows around events (playbacks and
%controls), on the REAL time axis of the recording.
%
%   W = eventTracks(E, h5Folder, keptFolder)
%   W = eventTracks('session_events.csv', h5Folder, keptFolder, 'Pre', 60, ...)
%
%   E           event struct from playbackEvents, or its CSV file
%   h5Folder    folder (searched recursively) with the SLEAP analysis .h5
%               files of this recording. Each .h5 is matched to its
%               original video through the video path stored inside it
%               ("..._001_edit.avi" -> "..._001.avi").
%   keptFolder  folder (searched recursively) with the "<video>_kept.txt"
%               logs from keptFrames.bat: which original frames mpdecimate
%               kept, i.e. which original frame each SLEAP frame is.
%
%   Why: the tracked videos were made with mpdecimate, which drops
%   duplicate frames AND frames in which nothing in the image changed
%   (all animals still). SLEAP frame numbers therefore do not run at a
%   fixed rate. With the kept-frame log, every SLEAP frame gets its
%   original frame number, and dropped stretches are filled with the last
%   kept positions (the image did not change, so neither did the
%   animals). Stretches longer than a normal duplicate run are flagged as
%   'still' (whole-group stillness).
%
%   Windows are sampled every 'Step' seconds (default 0.5 s = the real
%   2 fps) from -Pre to +Post seconds around each event frame. Time 0 is
%   the event's estimated frame (uncertainty +/- E.windowHalfFrames).
%
%   Options
%     'Pre', 'Post'     seconds before / after the event (default 60, 60)
%     'Step'            sampling step in s (default 0.5)
%     'FilesPerSec'     original video frame rate (default 10)
%     'BodyNodes'       nodes averaged for the body position
%                       (default {'tectum','left eye','right eye','gut'};
%                       tail nodes are left out, they are often missing)
%     'RespWin'         response window after the event, s (default 3)
%     'BaseWin'         pre-event window to judge the state, s (default 10)
%     'MoveThresh'      speed (px/s) counted as moving; default [] = split
%                       of all window speeds into jitter vs. movement
%                       (two clusters on log speed). Check it, then fix it
%                       for the final analysis so all nights use the same.
%     'Plot'            default true
%
%   Output W: struct with
%     .events     the event table (as given)
%     .t          1 x nT time axis (s, relative to event)
%     .x, .y      nT x nTracks x nEvents body position (px)
%     .speed      nT x nTracks x nEvents (px/s), displacement per Step
%     .still      nT x nEvents  true where the frame lies in a stretch
%                 mpdecimate dropped (no change in the whole image)
%     .valid      nT x nEvents  false outside the video / no data
%     .summary    one row per event x animal: type, phase, preState
%                 ('rest'/'active'), baseline speed, peak speed in the
%                 response window, moved (true/false)
%     .moveThresh threshold used

    p = inputParser;
    p.addParameter('Pre', 60);
    p.addParameter('Post', 60);
    p.addParameter('Step', 0.5);
    p.addParameter('FilesPerSec', 10);
    p.addParameter('BodyNodes', {'tectum', 'left eye', 'right eye', 'gut'});
    p.addParameter('RespWin', 3);
    p.addParameter('BaseWin', 10);
    p.addParameter('MoveThresh', []);
    p.addParameter('Plot', true);
    p.parse(varargin{:});
    opt = p.Results;

    if ischar(E) || isstring(E)
        E = readEventsCsv(char(E));
    end
    fps = opt.FilesPerSec;
    stepF = round(opt.Step * fps);
    offs = (-round(opt.Pre / opt.Step):round(opt.Post / opt.Step)) * stepF;   % frames
    t = offs / fps;
    nT = numel(offs); nE = numel(E);

    % ---- index .h5 files and kept logs by original video name ------------
    H = indexH5(h5Folder);
    K = indexKept(keptFolder);
    vids = unique({E.video});
    vids = vids(~cellfun(@isempty, vids));
    D = struct();
    nTracks = 0;
    for k = 1:numel(vids)
        key = videoKey(vids{k});
        if ~isfield(H, key)
            error('eventTracks:h5', 'No .h5 file whose video path matches %s', vids{k});
        end
        if ~isfield(K, key)
            error('eventTracks:kept', 'No %s_kept.txt log found in %s', key, keptFolder);
        end
        d = loadVideoData(H.(key), K.(key), opt, fps);
        D.(key) = d;
        nTracks = max(nTracks, size(d.cx, 2));
        fprintf('  %s: %d SLEAP frames, %d tracks, %.1f%% of time in dropped still stretches\n', ...
                vids{k}, numel(d.kept), size(d.cx, 2), 100 * d.stillFraction);
    end

    % ---- windows ------------------------------------------------------------
    X = nan(nT, nTracks, nE); Y = X; V = X;
    still = false(nT, nE); valid = false(nT, nE);
    for e = 1:nE
        if isempty(E(e).video) || ~isfinite(E(e).frameInVideo), continue; end
        d = D.(videoKey(E(e).video));
        f = E(e).frameInVideo + offs;                 % original frame numbers
        in = f >= d.kept(1) & f <= d.lastFrame;
        if any(~in)
            fprintf('  event %d: %d of %d samples outside %s (video boundary), left empty\n', ...
                    E(e).eventId, sum(~in), nT, E(e).video);
        end
        % index of the last kept frame at or before each f
        idx = zeros(size(f));
        idx(in) = sum(bsxfun(@le, d.kept(:), f(in)), 1);
        ok = in & idx > 0;
        nt = size(d.cx, 2);
        X(ok, 1:nt, e) = d.cx(idx(ok), :);
        Y(ok, 1:nt, e) = d.cy(idx(ok), :);
        % still = beyond the normal duplicate run of the last kept image,
        % i.e. inside a stretch mpdecimate dropped because nothing changed
        gapLen = f(ok) - d.kept(idx(ok))';
        still(ok, e) = gapLen(:) >= d.medRun;
        valid(ok, e) = true;
    end
    V(2:end, :, :) = sqrt(diff(X, 1, 1) .^ 2 + diff(Y, 1, 1) .^ 2) / opt.Step;

    % ---- movement threshold and summary ----------------------------------
    if isempty(opt.MoveThresh)
        % split speeds into two clusters on a log scale (keypoint jitter
        % vs. real movement); check the value on your data and fix it
        % with 'MoveThresh' for the final analysis
        allV = V(isfinite(V));
        opt.MoveThresh = exp(twoCluster(log(allV + 1))) - 1;
    end
    base = t >= -opt.BaseWin & t < 0;
    resp = t > 0 & t <= opt.RespWin;
    S = struct('eventId', {}, 'type', {}, 'number', {}, 'matchedTo', {}, 'phase', {}, ...
               'track', {}, 'preState', {}, 'baseSpeed', {}, 'peakSpeed', {}, 'moved', {});
    for e = 1:nE
        for a = 1:nTracks
            vb = V(base, a, e); vr = V(resp, a, e);
            if all(~isfinite(vb)) || all(~isfinite(vr)), continue; end
            s.eventId = E(e).eventId; s.type = E(e).type; s.number = E(e).number;
            s.matchedTo = E(e).matchedTo; s.phase = E(e).phase; s.track = a;
            s.baseSpeed = mean(vb(isfinite(vb)));
            s.preState = ternary(max(vb(isfinite(vb))) < opt.MoveThresh, 'rest', 'active');
            s.peakSpeed = max(vr(isfinite(vr)));
            s.moved = s.peakSpeed >= opt.MoveThresh;
            S(end + 1) = s; %#ok<AGROW>
        end
    end

    W.events = E; W.t = t; W.x = X; W.y = Y; W.speed = V;
    W.still = still; W.valid = valid; W.summary = S; W.moveThresh = opt.MoveThresh;

    printSummary(S, opt);
    if opt.Plot, plotWindows(W, opt); end
end


% =========================================================================
function d = loadVideoData(h5file, keptFile, opt, fps)
    tr = h5read(h5file, '/tracks');            % frames x nodes x 2 x tracks
    nodes = cellstr(readStrings(h5file, '/node_names'));
    sel = find(ismember(lower(strtrim(nodes)), lower(opt.BodyNodes)));
    if isempty(sel)
        warning('eventTracks:nodes', 'None of the BodyNodes found; using all nodes.');
        sel = 1:numel(nodes);
    end
    kept = readKept(keptFile, fps);
    nF = size(tr, 1);
    if numel(kept) ~= nF
        error('eventTracks:count', ['%s lists %d kept frames but %s has %d frames. The ', ...
              'kept-frame log does not match the tracked video (different ffmpeg ', ...
              'version or settings?).'], keptFile, numel(kept), h5file, nF);
    end
    d.kept = kept(:);
    d.cx = squeeze(mean_nan(tr(:, sel, 1, :), 2));   % frames x tracks
    d.cy = squeeze(mean_nan(tr(:, sel, 2, :), 2));
    if size(tr, 4) == 1, d.cx = d.cx(:); d.cy = d.cy(:); end
    gaps = diff([d.kept; d.kept(end) + 1]);           % frames until next kept frame
    d.medRun = median(gaps);                           % normal duplicate run (~5)
    long = gaps > max(6, round(1.5 * d.medRun));       % kept frame followed by dropped stillness
    d.lastFrame = d.kept(end) + d.medRun - 1;
    d.stillFraction = sum(gaps(long) - d.medRun) / (d.lastFrame - d.kept(1) + 1);
end


function kept = readKept(file, fps)
% Original frame numbers (1-based) kept by mpdecimate, from showinfo log.
    txt = fileread(file);
    tok = regexp(txt, 'Parsed_showinfo[^\n]*?pts_time:\s*([-\d.eE]+)', 'tokens');
    if isempty(tok)
        error('eventTracks:keptlog', 'No showinfo lines in %s', file);
    end
    kept = round(cellfun(@(c) str2double(c{1}), tok) * fps) + 1;
    if any(diff(kept) <= 0)
        error('eventTracks:keptorder', 'Kept frames in %s are not increasing.', file);
    end
end


function s = readStrings(file, ds)
    s = h5read(file, ds);
    if isstring(s), s = cellstr(s); end
    if ischar(s), s = cellstr(s); end
    s = cellfun(@(x) deblank(char(x(:)')), s, 'UniformOutput', false);
end


function H = indexH5(folder)
    H = struct();
    f = findFiles(folder, '.h5');
    for i = 1:numel(f)
        try
            vp = readStrings(f{i}, '/video_path');
            key = videoKey(regexprep(vp{1}, '_edit(\.\w+)$', '$1'));
            H.(key) = f{i};
        catch
        end
    end
end


function K = indexKept(folder)
    K = struct();
    f = findFiles(folder, '_kept.txt');
    for i = 1:numel(f)
        [~, nm] = fileparts(f{i});
        K.(videoKey(regexprep(nm, '_kept$', ''))) = f{i};
    end
end


function key = videoKey(nameOrPath)
% Struct-safe key from a video file name (without folder and extension).
    nameOrPath = strrep(nameOrPath, '\', '/');
    [~, nm] = fileparts(nameOrPath);
    key = matlab.lang.makeValidName(lower(nm));
end


function out = findFiles(folder, suffix)
    out = {};
    L = dir(folder);
    for i = 1:numel(L)
        if any(strcmp(L(i).name, {'.', '..'})), continue; end
        p = fullfile(folder, L(i).name);
        if L(i).isdir
            out = [out, findFiles(p, suffix)]; %#ok<AGROW>
        elseif numel(L(i).name) >= numel(suffix) && ...
               strcmpi(L(i).name(end - numel(suffix) + 1:end), suffix)
            out{end + 1} = p; %#ok<AGROW>
        end
    end
end


function thr = twoCluster(x)
    thr = (min(x) + max(x)) / 2;
    for it = 1:100
        lo = x(x < thr); hi = x(x >= thr);
        if isempty(lo) || isempty(hi), break; end
        t2 = (mean(lo) + mean(hi)) / 2;
        if abs(t2 - thr) < 1e-9, break; end
        thr = t2;
    end
end


function m = mean_nan(x, dim)
    n = sum(~isnan(x), dim);
    x(isnan(x)) = 0;
    m = sum(x, dim) ./ n;
    m(n == 0) = NaN;
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function E = readEventsCsv(file)
    fid = fopen(file, 'r');
    hdr = strsplit(fgetl(fid), ',');
    E = struct('eventId', {}, 'type', {}, 'number', {}, 'matchedTo', {}, 'phase', {}, ...
               'video', {}, 'frameInVideo', {}, 'windowHalfFrames', {});
    col = @(name) find(strcmp(hdr, name));
    while true
        l = fgetl(fid);
        if ~ischar(l), break; end
        c = strsplit(l, ',');
        e.eventId = str2double(c{col('Event')});
        e.type = c{col('Type')};
        e.number = str2double(c{col('No.')});
        e.matchedTo = str2double(c{col('Matched to')});
        e.phase = c{col('Phase')};
        e.video = c{col('Video')};
        e.frameInVideo = str2double(c{col('Frame in video')});
        e.windowHalfFrames = (str2double(c{col('Window last')}) - ...
                              str2double(c{col('Window first')})) / 2;
        E(end + 1) = e; %#ok<AGROW>
    end
    fclose(fid);
end


% =========================================================================
function printSummary(S, opt)
    fprintf('\n  Movement threshold: %.1f px/s.  Response window 0-%g s, state from -%g-0 s\n', ...
            opt.MoveThresh, opt.RespWin, opt.BaseWin);
    fprintf('  %-9s %-6s %-7s %8s %10s\n', 'Type', 'Phase', 'State', 'n', 'Moved %');
    types = {'playback', 'control'}; phases = {'dark', 'light'}; states = {'rest', 'active'};
    for i = 1:2
        for j = 1:2
            for k = 1:2
                m = strcmp({S.type}, types{i}) & strcmp({S.phase}, phases{j}) & ...
                    strcmp({S.preState}, states{k});
                if any(m)
                    fprintf('  %-9s %-6s %-7s %8d %9.0f%%\n', types{i}, phases{j}, ...
                            states{k}, sum(m), 100 * mean([S(m).moved]));
                end
            end
        end
    end
end


function plotWindows(W, opt)
    figure('Color', 'w', 'Name', 'Event-triggered speed');
    types = {'playback', 'control'}; phases = {'dark', 'light'};
    cols = [0.85 0.33 0.10; 0.40 0.40 0.40];
    for j = 1:2
        subplot(1, 2, j); hold on
        h = gobjects(0); lab = {};
        for i = 1:2
            m = strcmp({W.events.type}, types{i}) & strcmp({W.events.phase}, phases{j});
            if ~any(m), continue; end
            v = W.speed(:, :, m);
            v = reshape(v, size(v, 1), []);                 % time x (animal*event)
            mu = mean_nan(v, 2);
            se = sqrt(mean_nan((v - mu) .^ 2, 2)) ./ sqrt(sum(isfinite(v), 2));
            fill([W.t, fliplr(W.t)], [mu' + se', fliplr(mu' - se')], cols(i, :), ...
                 'EdgeColor', 'none', 'FaceAlpha', 0.2);
            h(end + 1) = plot(W.t, mu, 'Color', cols(i, :), 'LineWidth', 1.5); %#ok<AGROW>
            lab{end + 1} = sprintf('%s (n=%d)', types{i}, sum(m)); %#ok<AGROW>
        end
        xline(0, 'k:');
        yline(W.moveThresh, 'k--');
        xlabel('Time from event (s)'); ylabel('Speed (px/s)');
        title(phases{j});
        if ~isempty(h), legend(h, lab, 'Location', 'northeast'); end
        xlim([-opt.Pre, opt.Post]);
    end
end
