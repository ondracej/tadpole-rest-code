function R = dlcGroupRest(h5Folder, videoStarts, varargin)
%DLCGROUPREST  Group rest without identities, from DeepLabCut (or SLEAP)
%positions: for every animal detected at time t, it is resting when SOME
%detection lies within RestSpeed*Lag at t-Lag AND at t+Lag (nearest
%neighbour, any label). Label swaps therefore do not matter. A frame is only
%scored when the frames at t-Lag and t+Lag hold at least as many detections
%(a missed animal would otherwise count as moving). The share of frames
%scored and the detections per frame are printed, per bin, to check that
%missed animals are not concentrated in one phase or at high rest.
%
%   R = dlcGroupRest('G:\Tadpoles\DLC_h5', {'G:\...\video_starts_stamps.xlsx', ...})
%
%   h5Folder     converted .analysis.h5 files (dlcToSleap)
%   videoStarts  xlsx file(s) with video/start (readStamps etc.); only files
%                with a start time are used, each placed at its own start.
%   Options
%     'FrameRate'   real images per second (default 2)
%     'RestSpeed'   px/s (default 2); or 'PxPerMm' + 'RestSpeedMm'
%     'Lag'         s on each side (default 1)
%     'LightsOff'/'LightsOn'   clock times of the schedule (default '20:38'/'08:31')
%     'BinMin'      minutes per row of the time table (default 60)
%     'Files'       regexp the file names must match (default: all)
%     'OutFile'     xlsx (default <h5Folder>\dlc_group_rest.xlsx)
%   Output R.bins (time, phase, detections per frame, rest %), R.phase
%   (light/dark totals), R.nights (per night and phase).
    p = inputParser;
    p.addParameter('FrameRate', 2);
    p.addParameter('RestSpeed', 2);
    p.addParameter('PxPerMm', []);
    p.addParameter('RestSpeedMm', []);
    p.addParameter('Lag', 1);
    p.addParameter('LightsOff', '20:38');
    p.addParameter('LightsOn', '08:31');
    p.addParameter('BinMin', 60);
    p.addParameter('Files', '');
    p.addParameter('OutFile', '');
    p.parse(varargin{:}); opt = p.Results;
    thr = opt.RestSpeed;
    if ~isempty(opt.PxPerMm) && ~isempty(opt.RestSpeedMm), thr = opt.RestSpeedMm * opt.PxPerMm; end
    lagF = round(opt.Lag * opt.FrameRate); maxD = thr * opt.Lag;
    fprintf('Rest: some detection within %.2f px %g s before and after (%.2f px/s)\n', maxD, opt.Lag, thr);

    % start times
    vs = videoStarts; if ~iscell(vs), vs = {vs}; end
    names = {}; starts = [];
    for q = 1:numel(vs)
        T = readtable(vs{q}, 'TextType', 'char');
        st = T.start; if ~iscell(st), st = cellstr(st); end
        for r = 1:height(T)
            [~, nm] = fileparts(T.video{r});
            names{end + 1} = lower(nm); starts(end + 1) = datenum(st{r}, 'yyyy-mm-dd HH:MM:SS'); %#ok<AGROW>
        end
    end
    F = dir(fullfile(h5Folder, '*.analysis.h5'));
    if ~isempty(opt.Files), F = F(~cellfun(@isempty, regexp({F.name}, opt.Files, 'once'))); end
    tAll = []; nDet = []; nRest = []; nAllT = [];
    fprintf('Files:\n');
    for k = 1:numel(F)
        nm = lower(regexprep(F(k).name, '\.analysis\.h5$', ''));
        j = find(strcmp(names, nm), 1);
        if isempty(j), continue; end
        tr = h5read(fullfile(F(k).folder, F(k).name), '/tracks');   % frames x nodes x 2 x animals
        nodes = lower(cellstr(string(h5read(fullfile(F(k).folder, F(k).name), '/node_names'))));
        it = find(strcmp(nodes, 'tectum'), 1); if isempty(it), it = 1; end
        X = squeeze(tr(:, it, 1, :)); Y = squeeze(tr(:, it, 2, :));
        mx = squeeze(mean(tr(:, :, 1, :), 2, 'omitnan')); my = squeeze(mean(tr(:, :, 2, :), 2, 'omitnan'));
        X(~isfinite(X)) = mx(~isfinite(X)); Y(~isfinite(Y)) = my(~isfinite(Y));
        nAll = sum(isfinite(X), 2);
        [nd, nr] = restCount(X, Y, lagF, maxD);
        scored = mean(isfinite(nr) & nAll > 0);
        t = starts(j) + ((1:size(X, 1))' - 1) / opt.FrameRate / 86400;
        tAll = [tAll; t]; nDet = [nDet; nd]; nRest = [nRest; nr]; %#ok<AGROW>
        fprintf('  %-40s start %s, %6d frames, %.1f animals/frame, %.0f%% of frames scored, rest %.0f%%\n', F(k).name, ...
                datestr(starts(j), 'dd mmm HH:MM:SS'), size(X, 1), mean(nAll), 100 * scored, 100 * sum(nr(isfinite(nr))) / max(sum(nd), 1));
        nAllT = [nAllT; nAll]; %#ok<AGROW>
    end
    if isempty(tAll), error('dlcGroupRest:none', 'No .h5 file had a start time.'); end
    [tAll, o] = sort(tAll); nDet = nDet(o); nRest = nRest(o); nAllT = nAllT(o);
    ok = nDet > 0 & isfinite(nRest);
    tFull = tAll; nFull = nAllT;                     % every frame, for detections per bin
    tAll = tAll(ok); nDet = nDet(ok); nRest = nRest(ok);

    % phase from the schedule
    off = clockFrac(opt.LightsOff); on = clockFrac(opt.LightsOn);
    tod = mod(tAll, 1);
    dark = tod >= off | tod < on;
    % bins
    b0 = floor(tAll(1) * 1440 / opt.BinMin) * opt.BinMin / 1440;
    bin = floor((tAll - b0) * 1440 / opt.BinMin);
    ub = unique(bin);
    bt = b0 + ub * opt.BinMin / 1440; br = nan(numel(ub), 1); bd = br; bph = cell(numel(ub), 1);
    for i = 1:numel(ub)
        w = bin == ub(i);
        br(i) = 100 * sum(nRest(w)) / sum(nDet(w));
        wf = floor((tFull - b0) * 1440 / opt.BinMin) == ub(i); bd(i) = mean(nFull(wf));
        f = mean(dark(w)); bph{i} = ternary(f > 0.5, 'dark', 'light');
        if f > 0 && f < 1, bph{i} = [bph{i} ' (switch)']; end
    end
    R.bins = table(cellstr(datestr(bt, 'dd-mmm HH:MM')), bph, round(bd, 2), round(br, 1), ...
                   'VariableNames', {'start', 'phase', 'animalsPerFrame', 'restPct'});
    okb = isfinite(bd) & isfinite(br);
    if sum(okb) >= 4
        c = corrcoef(bd(okb), br(okb));
        fprintf('Detections per frame vs rest across bins: r = %+.2f (strongly negative = resting animals are missed more often)\n', c(1, 2));
    end
    fprintf('\n%s\n', 'Per bin:'); disp(R.bins)
    % per phase and per night (night = dark period starting that evening; light = that day)
    night = floor(tAll - on);                        % day index: light period then the following night
    rows = {};
    for d = unique(night)'
        for ph = [0 1]
            w = night == d & dark == ph;
            if sum(w) < 600, continue; end
            rows(end + 1, :) = {datestr(d + on, 'dd mmm'), ternary(ph, 'dark', 'light'), sum(w) / opt.FrameRate / 3600, ...
                                mean(nDet(w)), 100 * sum(nRest(w)) / sum(nDet(w))}; %#ok<AGROW>
        end
    end
    R.nights = cell2table(rows, 'VariableNames', {'day', 'phase', 'hours', 'animalsPerFrame', 'restPct'});
    fprintf('Per day (light from lights-on, then the night after it):\n'); disp(R.nights)
    for ph = [0 1]
        w = dark == ph;
        fprintf('  %-5s %6.1f h  rest %5.1f%%  (%.2f animals per frame)\n', ternary(ph, 'dark', 'light'), ...
                sum(w) / opt.FrameRate / 3600, 100 * sum(nRest(w)) / max(sum(nDet(w)), 1), mean(nDet(w)));
    end
    out = opt.OutFile; if isempty(out), out = fullfile(h5Folder, 'dlc_group_rest.xlsx'); end
    try
        writetable(R.bins, out, 'Sheet', 'bins'); writetable(R.nights, out, 'Sheet', 'days');
        fprintf('Saved %s\n', out);
    catch err
        fprintf('Could not write %s: %s\n', out, err.message);
    end
end


function [nd, nr] = restCount(X, Y, lagF, maxD)
% per frame: detections, and detections with some detection within maxD
% lagF frames before AND after (identity-free)
    nF = size(X, 1); nd = sum(isfinite(X), 2); nr = nan(nF, 1);
    for f = 1 + lagF:nF - lagF
        a = isfinite(X(f, :)); if ~any(a), nr(f) = 0; continue; end
        b = isfinite(X(f - lagF, :)); c = isfinite(X(f + lagF, :));
        % score only when the frames before and after hold at least as many
        % detections: otherwise a missed animal would look like movement
        if sum(b) < sum(a) || sum(c) < sum(a), continue; end
        x = X(f, a)'; y = Y(f, a)';
        db = min(hypot(x - X(f - lagF, b), y - Y(f - lagF, b)), [], 2);
        dc = min(hypot(x - X(f + lagF, c), y - Y(f + lagF, c)), [], 2);
        nr(f) = sum(db <= maxD & dc <= maxD);
    end
    nd(~isfinite(nr)) = 0;
end


function f = clockFrac(s)
    v = sscanf(s, '%d:%d'); f = (v(1) * 60 + v(2)) / 1440;
end


function o = ternary(c, a, b)
    if c, o = a; else, o = b; end
end
