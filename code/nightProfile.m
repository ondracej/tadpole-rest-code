function P = nightProfile(files, startTimes, varargin)
%NIGHTPROFILE  Behaviour by hour after lights-off, pooled over nights.
%
%   P = nightProfile({'n1/drift.mat', 'n2/drift.mat'}, ...
%                    [datenum(2019,7,31,17,27,16), datenum(2019,8,1,21,42,0)], ...
%                    'LightsOff', '20:38:54', 'LightsOn', '09:14:00')
%
%   Input: drift.mat files from groupActivity(..., 'Drift', s) and, for each,
%   the clock time (datenum) of the first frame of its first video. If a
%   drift.mat already holds options.StartTime, give [] for it (or omit
%   startTimes altogether).
%
%   Every drift sample is placed on a 24-h axis that starts at lights-off:
%   0 ... darkness length = dark phase, then the light phase. Per hourly bin
%   it counts the followed animals per class (still, in place, drifting,
%   swimming) and reports the fractions per night and pooled.
%
%   Pooled = mean over nights (every night counts equally), with s.e.m.
%   over nights where at least 2 nights have that hour. Within the dark
%   phase, a trend test (Cochran-Armitage, pooled counts) asks whether the
%   still fraction changes across the night. Samples count animals, and the
%   same animals appear in many samples, so treat p-values as approximate;
%   the per-night columns show whether the pattern repeats.
%
%   Each night is one row (the light phase after lights-on belongs to the
%   night before); see 'MergeNights' for nights spread over several files.
%
%   Detection check per hour: 'det/smp' = animals detected per sample and
%   'lost' = detected animals that could not be followed. If these change
%   across the night, the class fractions can change for that reason alone,
%   so look at them before reading a trend. A last line gives the still
%   fractions with every lost animal counted as moving (lower bound).
%
%   Hours are counted from the light switches seen in the images of each
%   recording (printed, with the difference to the schedule); where a
%   recording does not contain the switch, the scheduled time is used.
%   'det/smp' counts all detections before keeping the NAnimals darkest, so
%   a value above the group size means false detections.
%
%   The phase of each sample comes from the image (dark / light), so the
%   lights-off/on times only place the samples on the axis. Samples whose
%   image phase disagrees with the schedule (e.g. a few minutes around a
%   switch) are left out and counted.
%
%   Options
%     'LightsOff'   clock time, 'hh:mm:ss' or hours (default '20:38:54')
%     'LightsOn'    clock time, 'hh:mm:ss' or hours (default '09:14:00')
%     'BinH'        bin width in hours (default 1)
%     'Names'       labels for the files (default: folder names); the date
%                   of lights-off is added per night
%     'OutFolder'   default 'nightProfile_results'
%     'Plot'        default true
%     'MergeNights' true (default): one row per night, however many recordings
%                   it is spread over (a night split between two sessions, or
%                   the morning in the next session's file, is pooled);
%                   false: one row per recording and night, as before Dec 2026
%     'DarkOnly'    true (default): drop rows with no dark samples (e.g. the
%                   afternoon before the first recorded lights-off)
%     'Exclude'     time windows to leave out entirely (samples and switches),
%                   e.g. an experimenter in the room: {'2019-07-24 20:48', '2019-07-24 21:50'};
%                   several windows as rows of a cell array, or an n x 2 array of datenums
%     'MaxSwitchMin' a switch seen more than this many minutes from the
%                   schedule is ignored (default 120): a brief darkening during
%                   handling or a lamp change is not a lights-off; samples whose
%                   image phase then disagrees with the schedule are left out

    p = inputParser;
    p.addParameter('LightsOff', '20:38:54');
    p.addParameter('LightsOn', '09:14:00');
    p.addParameter('BinH', 1);
    p.addParameter('Names', {});
    p.addParameter('OutFolder', 'nightProfile_results');
    p.addParameter('Plot', true);
    p.addParameter('MaxSwitchMin', 120);
    p.addParameter('MergeNights', true);
    p.addParameter('DarkOnly', true);
    p.addParameter('Exclude', {});
    p.parse(varargin{:});
    opt = p.Results;
    if ischar(files), files = {files}; end
    if nargin < 2 || isempty(startTimes), startTimes = nan(1, numel(files)); end
    opt.OutFolder = strtrim(char(opt.OutFolder));
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end
    offH = clockH(opt.LightsOff); onH = clockH(opt.LightsOn);
    darkLen = mod(onH - offH, 24);
    edges = 0:opt.BinH:24; nb = numel(edges) - 1; mid = edges(1:end - 1) + opt.BinH / 2;
    nFiles = numel(files);
    cls = {'still', 'in place', 'drifting', 'swimming'}; code = [0 3 1 2];
    fileNames = opt.Names;
    if isempty(fileNames), fileNames = cellfun(@folderName, files, 'UniformOutput', false); end
    % one row per night (a recording that spans two nights gives two rows;
    % the light phase after a night belongs to that night's row)
    rows = zeros(0, 2);                       % file, day number of lights-off
    K = zeros(0, nb, 4); N = zeros(0, nb); L = zeros(0, nb); DT = zeros(0, nb); NS = zeros(0, nb);
    nMismatch = zeros(1, nFiles); nExcl = zeros(1, nFiles);
    exW = exclWindows(opt.Exclude);
    for f = 1:nFiles
        tmp = load(files{f});
        if ~isfield(tmp, 'D'), error('nightProfile:input', '%s holds no drift results (D).', files{f}); end
        D = tmp.D;
        t0 = startTimes(min(f, numel(startTimes)));
        if isnan(t0)
            if isfield(D, 'options') && isfield(D.options, 'StartTime') && ~isempty(D.options.StartTime)
                t0 = D.options.StartTime;
            else
                error('nightProfile:start', 'No start time for %s: give it in startTimes.', files{f});
            end
        end
        % light switches seen in the images (consecutive samples < 10 min apart)
        smp = D.samples(arrayfun(@(e) ~(isempty(e.vectors) && e.n == 0 && e.nLost == 0), D.samples));
        tcs = t0 + [smp.t] / 86400; phs = [smp.phase];
        [tcs, o] = sort(tcs); phs = phs(o); smp = smp(o);
        if ~isempty(exW)                                     % 'Exclude': drop samples (and so switches) in the windows
            inW = any(tcs(:) >= exW(:, 1)' & tcs(:) <= exW(:, 2)', 2)';
            nExcl(f) = sum(inW); tcs = tcs(~inW); phs = phs(~inW); smp = smp(~inW);
        end
        sw = find(diff(phs) ~= 0 & diff(tcs) < 10 / 1440);
        offObs = (tcs(sw(phs(sw) == 1)) + tcs(sw(phs(sw) == 1) + 1)) / 2;   % light -> dark
        onObs = (tcs(sw(phs(sw) == 0)) + tcs(sw(phs(sw) == 0) + 1)) / 2;    % dark -> light
        keepOff = true(size(offObs)); keepOn = true(size(onObs));
        for q = 1:numel(offObs)
            sch = round(offObs(q) - offH / 24) + offH / 24; dm = (offObs(q) - sch) * 1440;
            note = ''; if abs(dm) > opt.MaxSwitchMin, keepOff(q) = false; note = '  -> ignored (not a scheduled switch)'; end
            fprintf('  %s: lights off seen at %s (schedule %s, %+.0f min)%s\n', fileNames{f}, ...
                    datestr(offObs(q), 'dd mmm HH:MM'), datestr(sch, 'HH:MM'), dm, note);
        end
        for q = 1:numel(onObs)
            sch = round(onObs(q) - onH / 24) + onH / 24; dm = (onObs(q) - sch) * 1440;
            note = ''; if abs(dm) > opt.MaxSwitchMin, keepOn(q) = false; note = '  -> ignored (not a scheduled switch)'; end
            fprintf('  %s: lights on  seen at %s (schedule %s, %+.0f min)%s\n', fileNames{f}, ...
                    datestr(onObs(q), 'dd mmm HH:MM'), datestr(sch, 'HH:MM'), dm, note);
        end
        offObs = offObs(keepOff); onObs = onObs(keepOn);
        for s = 1:numel(smp)
            e = smp(s); tc = tcs(s);
            if e.phase == 0
                % hours after lights-off: the switch seen in this recording, else the schedule
                a = offObs(offObs <= tc & offObs > tc - 14 / 24);
                if isempty(a), a = floor(tc - offH / 24) + offH / 24; else, a = a(end); end
                h = (tc - a) * 24;
                if h >= darkLen + 1, nMismatch(f) = nMismatch(f) + 1; continue; end   % dark far beyond the schedule
                h = min(h, darkLen - 1e-6);
                day = floor(a);
            else
                a = onObs(onObs <= tc & onObs > tc - 14 / 24);
                if isempty(a)
                    a = floor(tc - onH / 24) + onH / 24;
                    if (tc - a) * 24 >= 24 - darkLen, nMismatch(f) = nMismatch(f) + 1; continue; end  % light inside the scheduled night
                else
                    a = a(end);
                end
                h = darkLen + (tc - a) * 24;
                if h >= 24, nMismatch(f) = nMismatch(f) + 1; continue; end
                day = floor(a - darkLen / 24);                    % date of the lights-off before
            end
            r = find(rows(:, 2) == day & (opt.MergeNights | rows(:, 1) == f), 1);
            if isempty(r)
                rows(end + 1, :) = [f, day]; r = size(rows, 1); %#ok<AGROW>
                K(r, :, :) = 0; N(r, :) = 0; L(r, :) = 0; DT(r, :) = 0; NS(r, :) = 0;
            end
            b = min(nb, floor(h / opt.BinH) + 1);
            if ~isempty(e.vectors)
                c = e.vectors(:, 7);
                for k = 1:4, K(r, b, k) = K(r, b, k) + sum(c == code(k)); end
            end
            N(r, b) = N(r, b) + e.n;
            L(r, b) = L(r, b) + e.nLost;
            if isfield(e, 'nRaw') && ~isempty(e.nRaw), DT(r, b) = DT(r, b) + e.nRaw;
            elseif isfield(e, 'nDetected') && ~isempty(e.nDetected), DT(r, b) = DT(r, b) + e.nDetected;
            else, DT(r, b) = DT(r, b) + e.n + e.nLost; end
            NS(r, b) = NS(r, b) + 1;
        end
    end
    % nights without any dark sample (e.g. only the afternoon before a lights-off that
    % was not recorded) are not nights: drop them
    if opt.DarkOnly && ~isempty(rows)
        hasDark = sum(N(:, mid < darkLen), 2) > 0;
        if any(~hasDark)
            fprintf('  %d light-only row(s) dropped (no dark samples): %s\n', nnz(~hasDark), ...
                    strjoin(cellstr(datestr(rows(~hasDark, 2), 'dd mmm')), ', '));
        end
        rows = rows(hasDark, :); K = K(hasDark, :, :); N = N(hasDark, :); L = L(hasDark, :);
        DT = DT(hasDark, :); NS = NS(hasDark, :);
    end
    [~, o] = sort(rows(:, 2)); rows = rows(o, :); K = K(o, :, :); N = N(o, :); L = L(o, :); DT = DT(o, :); NS = NS(o, :);
    nN = size(rows, 1);
    names = cell(1, nN);
    for r = 1:nN
        if opt.MergeNights, names{r} = sprintf('night of %s', datestr(rows(r, 2), 'dd mmm yyyy'));
        else, names{r} = sprintf('%s, night of %s', fileNames{rows(r, 1)}, datestr(rows(r, 2), 'dd mmm yyyy')); end
    end

    % ---- fractions per night and pooled ------------------------------------
    F = K ./ max(N, 1); F(repmat(N == 0, [1 1 4])) = NaN;
    mu = nan(nb, 4); se = nan(nb, 4); nNights = sum(N > 0, 1)';
    for b = 1:nb
        for k = 1:4
            v = F(:, b, k); v = v(isfinite(v));
            if ~isempty(v), mu(b, k) = mean(v); end
            if numel(v) >= 2, se(b, k) = std(v) / sqrt(numel(v)); end
        end
    end
    dark = mid < darkLen;
    fprintf('\nLights off %s, on %s (dark %.1f h). %d night(s).\n', hms(offH), hms(onH), darkLen, nN);
    if any(nMismatch)
        fprintf('Left out (image phase does not fit the schedule even after the switches seen): %s samples\n', mat2str(nMismatch));
    end
    if any(nExcl), fprintf('Excluded by ''Exclude'': %s samples\n', mat2str(nExcl)); end
    detPer = sum(DT, 1) ./ max(sum(NS, 1), 1);                  % detected animals per sample
    lostFr = sum(L, 1) ./ max(sum(N + L, 1), 1);                % of detected, not followed
    fprintf('\n   %-9s %-6s %8s %8s %8s %8s %8s %7s %8s %6s', 'hours', 'phase', 'still', 'inPlace', 'drift', ...
            'swim', 'animals', 'nights', 'det/smp', 'lost');
    fprintf('   still per night\n');
    for b = 1:nb
        if nNights(b) == 0, continue; end
        fprintf('   %4.1f-%-4.1f %-6s %7.0f%% %7.0f%% %7.0f%% %7.0f%% %8d %7d   ', edges(b), edges(b + 1), ...
                ternary(dark(b), 'dark', 'light'), 100 * mu(b, 1), 100 * mu(b, 2), 100 * mu(b, 3), ...
                100 * mu(b, 4), sum(N(:, b)), nNights(b));
        fprintf('%8.1f %5.0f%%   ', detPer(b), 100 * lostFr(b));
        fprintf('%5.0f', 100 * F(:, b, 1)); fprintf('\n');
    end
    % trend of the still fraction across the dark phase (pooled counts)
    db = find(dark & sum(N, 1) > 0);
    if numel(db) >= 3
        [z, pT] = trendTest(sum(K(:, db, 1), 1), sum(N(:, db), 1));
        fprintf('\n   Still fraction across the dark phase: trend z = %+.2f, p = %.2g (pooled counts, approximate)\n', z, pT);
        for f = 1:nN
            m = db(N(f, db) > 0);
            if numel(m) >= 3
                [zf, pf] = trendTest(K(f, m, 1), N(f, m));
                fprintf('     %-40s z = %+.2f, p = %.2g\n', names{f}, zf, pf);
            end
        end
        P.trend = struct('z', z, 'p', pT);
    end
    % light vs. last 3 h of the dark vs. first 3 h of the dark
    first3 = dark & mid < 3; last3 = dark & mid > darkLen - 3; light = ~dark;
    fprintf('\n   Still: first 3 h of dark %.0f%%, last 3 h of dark %.0f%%, light %.0f%% (pooled counts)\n', ...
            100 * share(K, N, first3), 100 * share(K, N, last3), 100 * share(K, N, light));

    P.edges = edges; P.mid = mid; P.dark = dark; P.classes = cls;
    P.detectedPerSample = detPer; P.lostFraction = lostFr; P.lost = L; P.detected = DT; P.nSamples = NS;
    P.nights = rows;
    P.counts = K; P.n = N; P.perNight = F; P.mean = mu; P.sem = se; P.names = names;
    P.lightsOff = offH; P.lightsOn = onH; P.darkHours = darkLen;
    save(fullfile(opt.OutFolder, 'nightProfile.mat'), 'P');
    writeCsv(P, fullfile(opt.OutFolder, 'nightProfile.csv'));
    fprintf(['\n   det/smp = animals detected per sample (should stay near the group size all night: if it\n', ...
             '   falls, fewer animals are seen and the fractions may shift); lost = detected but not followed\n', ...
             '   (mostly fast swimmers): a rise in "lost" lowers the swimming fraction.\n']);
    fprintf(['   If every lost animal had been moving: still first 3 h %.0f%%, last 3 h %.0f%%, ', ...
             'light %.0f%%\n'], 100 * share(K, N + L, first3), 100 * share(K, N + L, last3), ...
            100 * share(K, N + L, light));
    fprintf('\nSaved to %s\n', opt.OutFolder);
    if opt.Plot, plotProfile(P); end
end


% =========================================================================
function h = clockH(x)
    if ischar(x) || isstring(x)
        v = sscanf(char(x), '%d:%d:%d');
        v(end + 1:3) = 0; h = v(1) + v(2) / 60 + v(3) / 3600;
    else
        h = x;
    end
end


function s = hms(h)
    s = sprintf('%02d:%02d', floor(h), round(mod(h, 1) * 60));
end


function v = share(K, N, m)
    v = sum(sum(K(:, m, 1))) / max(sum(sum(N(:, m))), 1);
end


function [z, p] = trendTest(k, n)
% Cochran-Armitage trend test, scores 0, 1, 2, ...
    k = k(:); n = n(:); x = (0:numel(k) - 1)';
    pp = sum(k) / sum(n);
    T = sum(x .* (k - n * pp));
    V = pp * (1 - pp) * (sum(n .* x .^ 2) - sum(n .* x) ^ 2 / sum(n));
    if V <= 0, z = 0; p = 1; return; end
    z = T / sqrt(V); p = erfc(abs(z) / sqrt(2));
end


function plotProfile(P)
    figure('Color', 'w', 'Name', 'Night profile', 'Position', [80 80 900 650]);
    cols = [0.2 0.2 0.2; 0.3 0.65 0.3; 0.2 0.45 0.8; 0.85 0.2 0.2];
    subplot(2, 1, 1); hold on
    yl = [0 1];
    patch([0 P.darkHours P.darkHours 0], [yl(1) yl(1) yl(2) yl(2)], [0.88 0.88 0.92], 'EdgeColor', 'none');
    for f = 1:size(P.perNight, 1)
        plot(P.mid, P.perNight(f, :, 1), '-', 'Color', [0.65 0.65 0.65]);
    end
    ok = isfinite(P.mean(:, 1))';
    errorbar(P.mid(ok), P.mean(ok, 1), zeroNaN(P.sem(ok, 1)), 'k-o', 'LineWidth', 1.5, 'MarkerFaceColor', 'k');
    ylim(yl); xlim([0 24]); ylabel('Fraction still');
    title('Still animals by hour after lights-off (grey: single nights; black: mean \pm s.e.m.)');
    subplot(2, 1, 2); hold on
    patch([0 P.darkHours P.darkHours 0], [0 0 1 1], [0.88 0.88 0.92], 'EdgeColor', 'none');
    h = gobjects(1, 4);
    for k = 1:4
        h(k) = plot(P.mid, P.mean(:, k), '-o', 'Color', cols(k, :), 'LineWidth', 1.3, 'MarkerFaceColor', cols(k, :));
    end
    ylim([0 1]); xlim([0 24]); xlabel('Hours after lights-off (shaded = dark)'); ylabel('Fraction of animals');
    legend(h, P.classes, 'Location', 'eastoutside');
end


function x = zeroNaN(x)
    x(~isfinite(x)) = 0;
end


function writeCsv(P, f)
    fid = fopen(f, 'w');
    fprintf(fid, 'hourFrom,hourTo,phase,still,inPlace,drifting,swimming,animals,nights\n');
    for b = 1:numel(P.mid)
        if sum(P.n(:, b)) == 0, continue; end
        fprintf(fid, '%.2f,%.2f,%s,%.4f,%.4f,%.4f,%.4f,%d,%d\n', P.edges(b), P.edges(b + 1), ...
                ternary(P.dark(b), 'dark', 'light'), P.mean(b, :), sum(P.n(:, b)), sum(P.n(:, b) > 0));
    end
    fclose(fid);
end


function n = folderName(f)
    [d, ~] = fileparts(f); [~, n] = fileparts(d);
    if isempty(n), n = f; end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function W = exclWindows(E)
% 'Exclude' -> n x 2 datenums
    if isempty(E), W = zeros(0, 2); return; end
    if isnumeric(E), W = reshape(E, [], 2); return; end
    if ~iscell(E), error('nightProfile:exclude', '''Exclude'' must be a cell array of {start, end} times.'); end
    if size(E, 2) ~= 2, E = reshape(E, 2, [])'; end
    W = zeros(size(E, 1), 2);
    for k = 1:numel(E)
        v = E{k};
        if isa(v, 'datetime'), v = datenum(v);
        elseif ~isnumeric(v)
            v = strtrim(char(v));
            if numel(v) == 19, v = datenum(v, 'yyyy-mm-dd HH:MM:SS');
            elseif numel(v) == 16, v = datenum(v, 'yyyy-mm-dd HH:MM');
            else, v = datenum(v); end
        end
        W(k) = v;
    end
end
