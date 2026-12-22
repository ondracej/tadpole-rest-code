function B = dayProfile(files, startTimes, varargin)
%DAYPROFILE  Behaviour per light and dark period across days in the setup.
%
%   B = dayProfile({'g1/drift.mat', 'g2/drift.mat', ...}, startTimes, ...
%                  'Group', {'G1', 'G2', ...}, 'Placed', placedTimes)
%
%   Input: drift.mat files from groupActivity(..., 'Drift', s), the clock
%   time (datenum) of the first frame of each recording ([] or NaN: taken
%   from the drift.mat's StartTime), the group of each recording (several
%   recordings of the same group get the same label) and when each group
%   was put into its jar/dish ('Placed', datenum per file; NaN = start of
%   the recording, i.e. "time since recording started" instead).
%
%   Every light or dark period of every group is one row (parts recorded in
%   different sessions are merged)
%   ("period"): its still / in place / drifting / swimming fractions,
%   detected animals per sample, lost fraction, how many hours of it were
%   recorded, and the days in the setup at its middle. Periods with less
%   than 'MinHours' recorded are left out.
%
%   Time of night matters (in the 3-animal group quiet rest rose towards
%   the end of the night), so a period recorded only in part is not
%   directly comparable with a full one. Use 'DarkHours' / 'LightHours' to
%   compare the same window in every period, e.g. 'DarkHours', [0 3] = the
%   first 3 h after lights-off; the hours covered are printed per period.
%
%   Trend across days, per phase: least-squares slope of the still fraction
%   (per period) on days in the setup,
%     - across all periods (groups pooled), and
%     - within groups (each group its own baseline; needs a group with >= 2
%       periods of that phase): this is the cleaner test, because groups
%       differ in age and size.
%   Periods are the units, so p-values are about periods, not animals. With
%   few periods per phase, read the table and the plot rather than p.
%
%   Options
%     'Group'       labels, one per file (default: one group per file)
%     'Placed'      datenum per file when the animals were put in (default NaN)
%     'LightsOff'   default '20:38:54'
%     'LightsOn'    default '09:14:00'
%     'DarkHours'   [from to] hours after lights-off to use (default all)
%     'LightHours'  [from to] hours after lights-on to use (default all)
%     'MinHours'    min. recorded hours per period (default 1)
%     'OutFolder'   default 'dayProfile_results'
%     'Plot'        default true

    p = inputParser;
    p.addParameter('Group', {});
    p.addParameter('Placed', []);
    p.addParameter('LightsOff', '20:38:54');
    p.addParameter('LightsOn', '09:14:00');
    p.addParameter('DarkHours', [0 24]);
    p.addParameter('LightHours', [0 24]);
    p.addParameter('MinHours', 1);
    p.addParameter('OutFolder', 'dayProfile_results');
    p.addParameter('Plot', true);
    p.parse(varargin{:});
    opt = p.Results;
    if ischar(files), files = {files}; end
    nF = numel(files);
    if nargin < 2 || isempty(startTimes), startTimes = nan(1, nF); end
    grp = opt.Group;
    if isempty(grp), grp = cellfun(@folderName, files, 'UniformOutput', false); end
    if ischar(grp), grp = {grp}; end
    placed = opt.Placed;
    if isempty(placed), placed = nan(1, nF); end
    opt.OutFolder = strtrim(char(opt.OutFolder));
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end
    offH = clockH(opt.LightsOff); onH = clockH(opt.LightsOn);
    darkLen = mod(onH - offH, 24);
    code = [0 3 1 2];

    R = struct('file', {}, 'group', {}, 'phase', {}, 'start', {}, 'days', {}, 'hours', {}, ...
               'hoursFrom', {}, 'hoursTo', {}, 'samples', {}, 'animals', {}, 'frac', {}, ...
               'detected', {}, 'lost', {}, 'counts', {});
    % all samples of all files: group, period, time, data
    A = struct('g', {}, 'pid', {}, 'tc', {}, 'dark', {}, 'hIn', {}, 'pl', {}, 'e', {});
    for f = 1:nF
        tmp = load(files{f});
        D = tmp.D;
        t0 = startTimes(min(f, numel(startTimes)));
        if isnan(t0)
            if isfield(D, 'options') && isfield(D.options, 'StartTime') && ~isempty(D.options.StartTime)
                t0 = D.options.StartTime;
            else
                error('dayProfile:start', 'No start time for %s.', files{f});
            end
        end
        pl = placed(min(f, numel(placed)));
        if isnan(pl), pl = t0; end
        s = D.samples;
        s = s(arrayfun(@(e) e.n + e.nLost > 0, s));
        for q = 1:numel(s)
            tc = t0 + s(q).t / 86400;
            dark = s(q).phase == 0;                       % phase from the image
            % period: dark = night that started on the date of lights-off, light = that
            % date's day; up to 2 h early/late switches still land in the right period
            if dark
                day = floor(tc - (offH - 2) / 24); hIn = (tc - day - offH / 24) * 24;
            else
                day = floor(tc - (onH - 2) / 24); hIn = (tc - day - onH / 24) * 24;
            end
            hIn = max(hIn, 0);
            % image phase far outside the scheduled period (brief darkening during the day,
            % a lamp switched on at night): not part of a light/dark period -> left out
            if dark && hIn > darkLen + 2, continue; end
            if ~dark && hIn > 24 - darkLen + 2, continue; end
            if dark, okW = hIn >= opt.DarkHours(1) && hIn < opt.DarkHours(2);
            else, okW = hIn >= opt.LightHours(1) && hIn < opt.LightHours(2); end
            if ~okW, continue; end
            A(end + 1) = struct('g', grp{min(f, numel(grp))}, 'pid', day * 2 + ~dark, 'tc', tc, ...
                                'dark', dark, 'hIn', hIn, 'pl', pl, 'e', s(q)); %#ok<AGROW>
        end
    end
    % one row per group and period (sessions that share a period are merged)
    keys = strcat({A.g}, '|', arrayfun(@(a) sprintf('%d', a.pid), A, 'UniformOutput', false));
    [uk, ~, ki] = unique(keys);
    for u = 1:numel(uk)
        m = find(ki == u);
        a = A(m); e = [a.e]; tc = [a.tc];
        v = vertcat(e.vectors);
        r.file = NaN; r.group = a(1).g; r.phase = ternary(a(1).dark, 'dark', 'light');
        if a(1).dark, r.start = floor(a(1).pid / 2) + offH / 24; else, r.start = floor(a(1).pid / 2) + onH / 24; end
        r.days = mean(tc) - min([a.pl]);
        dtS = median(diff(sort(tc))) * 24;
        if isempty(dtS) || ~isfinite(dtS), dtS = 0; end
        r.hoursFrom = min([a.hIn]); r.hoursTo = max([a.hIn]) + dtS;
        r.hours = numel(m) * dtS;
        r.samples = numel(m); r.animals = sum([e.n]);
        cnt = zeros(1, 4);
        if ~isempty(v), for k = 1:4, cnt(k) = sum(v(:, 7) == code(k)); end, end
        r.counts = cnt; r.frac = cnt / max(sum(cnt), 1);
        if isfield(e, 'nRaw') && ~any(arrayfun(@(x) isempty(x.nRaw), e))
            r.detected = mean([e.nRaw]);
        elseif isfield(e, 'nDetected') && ~any(arrayfun(@(x) isempty(x.nDetected), e))
            r.detected = mean([e.nDetected]);
        else
            r.detected = mean([e.n] + [e.nLost]);
        end
        r.lost = sum([e.nLost]) / max(sum([e.n] + [e.nLost]), 1);
        if r.hours >= opt.MinHours, R(end + 1) = r; end %#ok<AGROW>
    end
    if isempty(R), error('dayProfile:empty', 'No period with at least %g h.', opt.MinHours); end
    [~, o] = sortrows([cellfun(@(g) find(strcmp(unique({R.group}), g)), {R.group})', [R.start]']);
    R = R(o);

    % ---- table ------------------------------------------------------------------
    fprintf('\nPer light/dark period (still / in place / drifting / swimming of the followed animals)\n');
    fprintf('  %-10s %-6s %-17s %6s %11s %7s %7s %7s %7s %7s %7s %6s\n', 'group', 'phase', 'period start', ...
            'days', 'hours', 'still', 'inPlace', 'drift', 'swim', 'animals', 'det/smp', 'lost');
    for r = R
        fprintf('  %-10s %-6s %-17s %6.1f %4.1f-%-5.1f %6.0f%% %6.0f%% %6.0f%% %6.0f%% %7d %7.1f %5.0f%%\n', ...
                r.group, r.phase, datestr(r.start, 'dd mmm HH:MM'), r.days, r.hoursFrom, r.hoursTo, ...
                100 * r.frac, r.animals, r.detected, 100 * r.lost);
    end
    fprintf('  days = days in the setup at the middle of the recorded part; hours = part of the period recorded\n');

    % ---- trend across days ---------------------------------------------------
    B.trend = struct();
    for ph = {'dark', 'light'}
        m = strcmp({R.phase}, ph{1});
        if sum(m) < 3, continue; end
        y = arrayfun(@(r) r.frac(1), R(m))'; x = [R(m).days]'; g = {R(m).group}';
        [b1, p1, n1] = slope(x, y, {});
        [b2, p2, n2, nG] = slope(x, y, g);
        fprintf('\n  %s: still fraction vs. days in the setup\n', upper(ph{1}));
        fprintf('    all periods (groups pooled):  %+.1f %%-points per day, p = %.2g (%d periods)\n', 100 * b1, p1, n1);
        if nG > 0
            fprintf('    within groups:                %+.1f %%-points per day, p = %.2g (%d periods in %d groups with >= 2)\n', ...
                    100 * b2, p2, n2, nG);
        else
            fprintf('    within groups: no group has >= 2 %s periods\n', ph{1});
        end
        B.trend.(ph{1}) = struct('pooledSlope', b1, 'pooledP', p1, 'withinSlope', b2, 'withinP', p2, ...
                                 'nPeriods', n1, 'nGroupsWithin', nG);
    end
    fprintf(['\n  Note: groups differ in age/size and were recorded on different days in the setup,\n', ...
             '  so a pooled trend mixes "days in setup" with "which group". Feeding times between\n', ...
             '  recordings are a further possible cause of day-to-day changes.\n']);

    B.periods = R; B.options = opt;
    save(fullfile(opt.OutFolder, 'dayProfile.mat'), 'B');
    writeCsv(R, fullfile(opt.OutFolder, 'day_profile.csv'));
    fprintf('\nSaved to %s\n', opt.OutFolder);
    if opt.Plot, plotDays(R); end
end


% =========================================================================
function [b, p, n, nG] = slope(x, y, g)
% Least-squares slope of y on x; with groups g: each group its own
% intercept (only groups with >= 2 values). p from the t distribution.
    nG = 0;
    if isempty(g)
        X = [ones(numel(x), 1), x];
    else
        [ug, ~, gi] = unique(g);
        cnt = accumarray(gi, 1);
        keep = cnt(gi) >= 2;
        x = x(keep); y = y(keep); gi = gi(keep);
        [~, ~, gi] = unique(gi);
        nG = max([gi; 0]);
        if nG == 0, b = NaN; p = NaN; n = 0; return; end
        X = [x, full(sparse((1:numel(x))', gi, 1, numel(x), nG))];
    end
    n = numel(y);
    df = n - size(X, 2);
    if df < 1 || rank(X) < size(X, 2), b = NaN; p = NaN; return; end
    beta = X \ y;
    res = y - X * beta;
    s2 = sum(res .^ 2) / df;
    C = s2 * inv(X' * X); %#ok<MINV>
    if isempty(g), k = 2; else, k = 1; end
    b = beta(k);
    t = b / sqrt(C(k, k));
    if ~isfinite(t), p = NaN; return; end
    p = betainc(df / (df + t ^ 2), df / 2, 0.5);           % two-sided
end


function plotDays(R)
    figure('Color', 'w', 'Name', 'Days in setup', 'Position', [80 80 1000 600]);
    groups = unique({R.group});
    cols = lines(max(numel(groups), 1));
    titles = {'still', 'in place', 'drifting', 'swimming'};
    for k = 1:4
        subplot(2, 2, k); hold on
        h = gobjects(0);
        for gI = 1:numel(groups)
            for ph = {'dark', 'light'}
                m = strcmp({R.group}, groups{gI}) & strcmp({R.phase}, ph{1});
                if ~any(m), continue; end
                x = [R(m).days]; y = arrayfun(@(r) r.frac(k), R(m));
                if strcmp(ph{1}, 'dark'), mk = 'o-'; fc = cols(gI, :); else, mk = 's--'; fc = 'w'; end
                hh = plot(x, y, mk, 'Color', cols(gI, :), 'MarkerFaceColor', fc, 'LineWidth', 1.2);
                if strcmp(ph{1}, 'dark'), h(end + 1) = hh; end %#ok<AGROW>
            end
        end
        ylim([0 1]); xlabel('Days in the setup'); ylabel('Fraction of animals'); title(titles{k});
        if k == 1 && ~isempty(h), legend(h, groups, 'Location', 'best'); end
    end
    annotation('textbox', [0.3 0.95 0.4 0.05], 'String', 'filled/solid = dark, open/dashed = light', ...
               'EdgeColor', 'none', 'HorizontalAlignment', 'center');
end


function writeCsv(R, file)
    fid = fopen(file, 'w');
    fprintf(fid, 'group,phase,periodStart,daysInSetup,hoursFrom,hoursTo,samples,animals,still,inPlace,drifting,swimming,detectedPerSample,lost\n');
    for r = R
        fprintf(fid, '%s,%s,%s,%.3f,%.2f,%.2f,%d,%d,%.4f,%.4f,%.4f,%.4f,%.2f,%.4f\n', r.group, r.phase, ...
                datestr(r.start, 'yyyy-mm-dd HH:MM'), r.days, r.hoursFrom, r.hoursTo, r.samples, r.animals, ...
                r.frac, r.detected, r.lost);
    end
    fclose(fid);
end


function h = clockH(x)
    if ischar(x) || isstring(x)
        v = sscanf(char(x), '%d:%d:%d');
        v(end + 1:3) = 0; h = v(1) + v(2) / 60 + v(3) / 3600;
    else
        h = x;
    end
end


function n = folderName(f)
    [d, ~] = fileparts(f); [~, n] = fileparts(d);
    if isempty(n), n = f; end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end
