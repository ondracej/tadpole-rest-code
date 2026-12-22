function P = prepSessions(sessions, varargin)
%PREPSESSIONS  Set up all sessions of sessions.xlsx before runSessions:
%check the sheet, group sessions by camera position, dish circle, excluded
%areas on the pooled detections, seed clicks and a calibration overview.
%
%   prepSessions('sessions.xlsx')                       % all steps
%   prepSessions('sessions.xlsx', 'Steps', {'exclude'}) % one step again
%
%   Steps (in this order; each can be run on its own later):
%     'check'     the sheet: video folders, number of videos, start times,
%                 duplicate names / results folders, image size, hours of
%                 light and dark per session (measured from the images, and
%                 expected from the lights-off/on times). Stops on errors.
%     'setup'     which sessions were filmed from the same camera position:
%                 each session's average image is compared with the others
%                 (image shift and similarity). You see the grouping as a
%                 table and a figure and confirm it, or type your own.
%                 Small camera shifts within a setup are measured and later
%                 applied to the circle and the excluded areas.
%     'circle'    one dish circle per setup, drawn (or kept) on the first
%                 session of the setup, copied to the other sessions with
%                 their shift (roi.mat in every results folder).
%     'seeds'     seed clicks for every session that has none of its own
%                 (clicks copied from other sessions are removed first).
%     'exclude'   detections in 120 frames per session (blue = dark, orange
%                 = light), pooled over all sessions of a setup on one image.
%                 Places where detections pile up in one session ("hot
%                 spots": the same spot in >= 'HotFraction' of that phase's
%                 (after the seeds, so only the analysis circle from your
%                 clicks counts; its edge is shown dashed)
%                 frames) are ringed: fixed structures, not animals. Draw
%                 the excluded areas once per setup; they are saved, shifted,
%                 to every session (exclude_extra.mat). A table then lists,
%                 per session, the hot spots still outside the excluded areas.
%     'calibrate' calibration of every session from its seeds: one table
%                 with animals found and false detections per frame, light
%                 and dark, with sessions to look at flagged.
%
%   Options
%     'Steps'         default all six, in the order above
%     'Seed'          seed frames per phase (default 5)
%     'Only'          session names to include (default all)
%     'Regroup'       true: redo the setup grouping (default: reuse)
%     'RedoDots'      true: recompute the detections for 'exclude'
%     'HotFraction'   default 0.15
%     'MaxShift'      largest camera shift (px) within one setup (default 40)
%     'MinSimilarity' image similarity needed for the same setup (default 0.5)
%     'LightsOff', 'LightsOn'   for the expected dark hours
%     'PrepFolder'    where the grouping is kept (default: folder of the sheet)
%     'GroupArgs'     extra groupActivity arguments for all sessions
%   Sheet column 'fps' (optional): real frames per second, if the video
%   files claim a wrong frame rate.
%   Sheet column 'phase' (optional): 'light' or 'dark' fixes the phase of the
%   whole session (when brightness is misleading, e.g. after the camera
%   aperture was changed); 'check' then reports it as such.
%   Sheet column 'excludeDark' (optional): 0 switches off the automatic
%   exclusion of large dark objects for that session (e.g. no speaker).
%   For scripted use (no clicking): 'Accept' true (take the grouping as
%   proposed), 'Circles' {[x y r] per setup}, 'Polys' {cell of polygons per
%   setup, in the first session's image}.

    p = inputParser;
    p.addParameter('Steps', {'check', 'setup', 'circle', 'seeds', 'exclude', 'calibrate'});
    p.addParameter('Seed', 5);
    p.addParameter('Only', {});
    p.addParameter('Regroup', false);
    p.addParameter('RedoDots', false);
    p.addParameter('HotFraction', 0.15);
    p.addParameter('HotMin', 4);
    p.addParameter('MaxShift', 40);
    p.addParameter('MinSimilarity', 0.5);
    p.addParameter('LightsOff', '20:38:54');
    p.addParameter('LightsOn', '09:14:00');
    p.addParameter('PrepFolder', '');
    p.addParameter('Accept', false);
    p.addParameter('Circles', {});
    p.addParameter('Polys', {});
    p.addParameter('GroupArgs', {});
    p.parse(varargin{:});
    opt = p.Results;
    groupArgs(opt.GroupArgs);
    if ischar(opt.Steps), opt.Steps = {opt.Steps}; end
    steps = lower(opt.Steps);

    T = readSessions(sessions);
    if ~isempty(opt.Only), T = T(ismember({T.name}, opt.Only)); end
    if isempty(T), error('prepSessions:none', 'No sessions selected.'); end
    if isempty(opt.PrepFolder)
        if ischar(sessions) || isstring(sessions), opt.PrepFolder = fileparts(char(sessions)); end
        if isempty(opt.PrepFolder), opt.PrepFolder = pwd; end
    end
    setupFile = fullfile(opt.PrepFolder, 'prep_setups.mat');
    P.sessions = T;

    % ---- 1. sheet and folders -------------------------------------------------
    info = [];
    if any(strcmp(steps, 'check')) || any(strcmp(steps, 'setup'))
        info = checkSheet(T, opt, any(strcmp(steps, 'check')));
        P.info = info;
    end

    % ---- 2. camera setups ---------------------------------------------------------
    G = [];
    if exist(setupFile, 'file') && ~opt.Regroup
        tmp = load(setupFile); G = tmp.G;
        if ~isequal(sort(G.names), sort({T.name}))
            if any(strcmp(steps, 'setup'))
                G = [];                                  % sessions changed: group again
            elseif any(ismember(steps, {'circle', 'exclude'}))
                G = alignSetups(G, T);
            else
                G = [];                                  % not needed for these steps
            end
        end
    end
    if any(strcmp(steps, 'setup')) && (isempty(G) || opt.Regroup)
        G = groupSetups(T, info, opt);
        save(setupFile, 'G');
        fprintf('Saved the setups to %s\n', setupFile);
    elseif any(strcmp(steps, 'setup'))
        fprintf('\nSetups from %s (''Regroup'', true to redo):\n', setupFile);
        printSetups(G);
    end
    needG = intersect(steps, {'circle', 'exclude'});
    if ~isempty(needG) && isempty(G)
        error('prepSessions:nosetup', 'Run the ''setup'' step first.');
    end
    P.setups = G;

    % ---- 3. dish circle per setup --------------------------------------------------
    if any(strcmp(steps, 'circle'))
        fprintf('\n=== DISH CIRCLE (one per setup) ===\n');
        for g = 1:max(G.setup)
            m = find(G.setup == g); r0 = m(G.isRef(m)); r0 = r0(1);
            S = T(strcmp({T.name}, G.names{r0}));
            roiFile = fullfile(S.outFolder, 'roi.mat');
            if numel(opt.Circles) >= g && ~isempty(opt.Circles{g})
                roi = opt.Circles{g};
            else
                old = [];
                if exist(roiFile, 'file'), tmp = load(roiFile); old = tmp.roi; end
                roi = askCircle(G.image{r0}, old, sprintf('Setup %d (%s)', g, S.name), S);
            end
            roi0 = roi;
            for k = m(:)'
                Sk = T(strcmp({T.name}, G.names{k}));
                rk = [roi0(1:2) + G.shift(k, :), roi0(3)];
                f = fullfile(Sk.outFolder, 'roi.mat');
                if exist(f, 'file')
                    tmp = load(f);
                    if norm(tmp.roi(1:2) - rk(1:2)) > 3 || abs(tmp.roi(3) - rk(3)) > 3
                        fprintf('  %-28s circle %s replaced by %s\n', Sk.name, mat2str(round(tmp.roi)), mat2str(round(rk)));
                    end
                end
                roi = rk; ensureDir(Sk.outFolder); save(f, 'roi');
                fprintf('  %-28s setup %d, circle %s\n', Sk.name, g, mat2str(round(rk)));
            end
        end
    end

    % ---- 4. seeds -----------------------------------------------------------------
    if any(strcmp(steps, 'seeds'))
        fprintf('\n=== SEED CLICKS (each session its own) ===\n');
        for s = 1:numel(T)
            S = T(s);
            [nOwn, nForeign] = cleanSeeds(S);
            if nForeign > 0
                fprintf('  %-28s removed %d seed frame(s) from another session or cut off a video\n', S.name, nForeign);
            end
            has = sessionPhases(S);                      % [dark light] present in this session
            if all(nOwn(has) >= min(3, opt.Seed))
                fprintf('  %-28s has its own seeds (%d dark, %d light frames): kept\n', S.name, nOwn(1), nOwn(2));
                continue
            end
            fprintf('  %-28s clicking %d light + %d dark frames ...\n', S.name, opt.Seed, opt.Seed);
            a = sessionArgs(S);
            groupActivity(S.videos, a{:}, 'Seed', opt.Seed);
        end
    end

    % ---- 5. excluded areas on pooled detections --------------------------------
    if any(strcmp(steps, 'exclude'))
        fprintf('\n=== EXCLUDED AREAS (one set per setup, on the detections of all its sessions) ===\n');
        dots = cell(1, numel(G.names));
        for k = 1:numel(G.names)
            S = T(strcmp({T.name}, G.names{k}));
            if ~exist(fullfile(S.outFolder, 'roi.mat'), 'file')
                error('prepSessions:roi', 'No circle for %s: run the ''circle'' step first.', S.name);
            end
            dots{k} = sessionDots(S, opt.RedoDots);
        end
        P.hot = cell(1, numel(G.names));
        rows = {};
        for g = 1:max(G.setup)
            m = find(G.setup == g); r0 = m(G.isRef(m)); r0 = r0(1);
            % pooled detections and hot spots in the first session's image
            pooled = zeros(0, 5); hotS = zeros(0, 4);
            for k = m(:)'
                d = dots{k};
                xy = d.dots(:, 1:2) - G.shift(k, :);
                pooled = [pooled; xy, d.dots(:, 3), repmat(k, size(xy, 1), 1), d.dots(:, 4)]; %#ok<AGROW>
                h = hotSpots(d, opt);
                if ~isempty(h)
                    hotS = [hotS; h(:, 1:2) - G.shift(k, :), h(:, 3), repmat(k, size(h, 1), 1)]; %#ok<AGROW>
                end
            end
            % existing areas: from the first session that has them
            old = {};
            for k = [r0, m(:)']
                S = T(strcmp({T.name}, G.names{k}));
                f = fullfile(S.outFolder, 'exclude_extra.mat');
                if exist(f, 'file')
                    tmp = load(f);
                    old = cellfun(@(q) q - G.shift(k, :), tmp.polys, 'UniformOutput', false);
                    if ~isempty(old), fprintf('  setup %d: starting from the %d area(s) of %s\n', g, numel(old), S.name); end
                    break
                end
            end
            S0 = T(strcmp({T.name}, G.names{r0}));
            tmp = load(fullfile(S0.outFolder, 'roi.mat')); roi0 = tmp.roi;
            if isfield(dots{r0}, 'roi') && numel(dots{r0}.roi) == 3
                roi0 = dots{r0}.roi;                     % analysis circle (from the seed clicks)
            end
            if numel(opt.Polys) >= g
                polys = opt.Polys{g};
            else
                img = dots{r0}.median{1}; if isempty(img), img = dots{r0}.median{2}; end
                FC = containers.Map();                           % sampled frames, read once
                viewFn = struct('view', @(x, y) showSpot(x, y, pooled, dots, G, T, FC), ...
                                'score', @(x, y) spotScore(x, y, pooled, dots, G, T, FC));
                polys = askPolys(img, roi0, dots{r0}.autoExcluded, pooled, hotS, old, ...
                                 sprintf('Setup %d: %s', g, strjoin(G.names(m), ', ')), viewFn);
            end
            % save shifted, and check every session's hot spots
            for k = m(:)'
                S = T(strcmp({T.name}, G.names{k}));
                polys_ = cellfun(@(q) q + G.shift(k, :), polys, 'UniformOutput', false);
                savePolys(fullfile(S.outFolder, 'exclude_extra.mat'), polys_);
                h = hotSpots(dots{k}, opt);
                inside = false(size(h, 1), 1);
                for q = 1:numel(polys_)
                    if ~isempty(h), inside = inside | inpolygon(h(:, 1), h(:, 2), polys_{q}(:, 1), polys_{q}(:, 2)); end
                end
                P.hot{k} = [h, inside];
                nD = sum(h(:, 3) == 0 & ~inside); nL = sum(h(:, 3) == 1 & ~inside);
                rows(end + 1, :) = {S.name, g, numel(polys_), size(h, 1), nD, nL}; %#ok<AGROW>
            end
        end
        fprintf('\n  %-28s %5s %6s %10s %16s %16s\n', 'session', 'setup', 'areas', 'hot spots', 'outside (dark)', 'outside (light)');
        for i = 1:size(rows, 1)
            flag = '';
            if rows{i, 5} + rows{i, 6} > 0, flag = '  <- check'; end
            fprintf('  %-28s %5d %6d %10d %16d %16d%s\n', rows{i, :}, flag);
        end
        fprintf(['  hot spot = detections at the same place in >= %.0f%% of a phase''s frames.\n', ...
                 '  "outside": not covered by the excluded areas. A few can be real resting places;\n', ...
                 '  many in one session = that session needs its own areas: run the step again with\n', ...
                 '  ''Only'' {that session} after moving it to its own setup (''Regroup'').\n'], 100 * opt.HotFraction);
    end

    % ---- 6. calibration overview ---------------------------------------------
    if any(strcmp(steps, 'calibrate'))
        fprintf('\n=== CALIBRATION (from each session''s own seeds) ===\n');
        C = cell(numel(T), 1);
        for s = 1:numel(T)
            S = T(s);
            fprintf('\n-- %s\n', S.name);
            a = sessionArgs(S);
            R = groupActivity(S.videos, a{:}, 'Prep', 'calibrate');
            C{s} = R.calibration;
        end
        P.calibration = C;
        fprintf('\n  %-28s %18s %18s\n', 'session', 'dark found / false', 'light found / false');
        for s = 1:numel(T)
            c = C{s};
            txt = {'          -', '          -'}; flag = '';
            for q = 1:numel(c)
                i = 1 + strcmp(c(q).phase, 'light');
                txt{i} = sprintf('%6.0f%% / %5.1f', 100 * c(q).hitRate, c(q).falsePerFrame);
                if c(q).hitRate < 0.7 || c(q).falsePerFrame > 1.5
                    flag = [flag, sprintf('  <- %s weak', c(q).phase)]; %#ok<AGROW>
                end
            end
            if isempty(c), flag = '  <- no seeds'; end
            fprintf('  %-28s %18s %18s%s\n', T(s).name, txt{1}, txt{2}, flag);
        end
        fprintf(['  found = clicked animals detected; false = detections per frame without an animal\n', ...
                 '  (cross-validated). Weak: < 70%% found or > 1.5 false/frame. False detections\n', ...
                 '  are mostly classed "still", so weak dark detection inflates rest in the dark.\n']);
    end
end


% =========================================================================
% 1. sheet
% =========================================================================
function info = checkSheet(T, opt, verbose)
    nameDup = dupes({T.name}); outDup = dupes(lower({T.outFolder}));
    offH = clockH(opt.LightsOff); onH = clockH(opt.LightsOn);
    info = struct('name', {}, 'nVideos', {}, 'start', {}, 'hours', {}, 'size', {}, 'darkMeasured', {}, ...
                  'darkExpected', {}, 'image', {}, 'darkImage', {}, 'ok', {});
    if verbose
        fprintf('\n=== SHEET ===\n');
        fprintf('  %-28s %6s %-17s %7s %10s %13s %13s\n', 'session', 'videos', 'start', 'hours', 'image', ...
                'dark h (img)', 'dark h (sch)');
    end
    bad = false;
    for s = 1:numel(T)
        S = T(s); r.name = S.name; r.ok = true;
        msg = '';
        L = aviDir(S.videos);
        if isempty(L), msg = 'no videos found (folder, file or pattern)'; r.ok = false; end
        r.nVideos = numel(L); r.start = NaN; r.hours = NaN; r.size = [NaN NaN];
        r.darkMeasured = NaN; r.darkExpected = NaN; r.image = []; r.darkImage = [];
        if r.ok
            names = {L.name};
            vids = fullfile({L.folder}, names);
            dur = zeros(1, numel(vids)); nf = dur; fr = dur;
            if verbose && numel(vids) > 1, fprintf('  %s: checking %d videos\n', S.name, numel(vids)); end
            for k = 1:numel(vids)
                if verbose
                    fprintf('    %2d/%d %-50s ', k, numel(vids), names{k}); drawnow;
                    tv = tic;
                end
                v = VideoReader(vids{k});
                nf(k) = videoFrames(vids{k});     % frames really readable
                if verbose, fprintf('%7d frames (%.0f s)\n', nf(k), toc(tv)); drawnow; end
                fr(k) = v.FrameRate;
                if isfield(S, 'fps') && isnumeric(S.fps) && ~isempty(S.fps) && isfinite(S.fps), fr(k) = S.fps; end
                dur(k) = nf(k) / fr(k);
            end
            r.hours = sum(dur) / 3600;
            r.start = toDatenum(S.startTime);
            if isnan(r.start), r.start = nameTime(names{1}); end
            % sample frames: image size, brightness (light/dark), average images
            nS = 48; cum = [0, cumsum(nf)];
            gi = unique(round(linspace(1, cum(end), nS)));
            b = zeros(1, numel(gi)); fr0 = cell(1, numel(gi)); tS = b;
            if verbose, fprintf('    sampling %d frames for brightness ', numel(gi)); drawnow; end
            for j = 1:numel(gi)
                if verbose && mod(j, 8) == 0, fprintf('.'); drawnow; end
                k = find(cum < gi(j), 1, 'last');
                f = double(gray(readFrameSafe(vids{k}, gi(j) - cum(k))));
                fr0{j} = f; b(j) = median(f(:));
                tS(j) = sum(dur(1:k - 1)) + (gi(j) - cum(k) - 1) / fr(k);
            end
            if verbose, fprintf(' done\n'); end
            r.size = size(fr0{1});
            isL = phaseSplit(b);
            switch sheetPhase(S)
                case 'light', isL(:) = true;
                case 'dark',  isL(:) = false;
            end
            r.darkMeasured = mean(~isL) * r.hours;
            if any(isL), r.image = median(cat(3, fr0{isL}), 3); end
            if any(~isL), r.darkImage = median(cat(3, fr0{~isL}), 3); end
            if isempty(r.image), r.image = r.darkImage; end
            if ~isnan(r.start)
                tc = r.start + tS / 86400;
                h = mod((tc - offH / 24) * 24, 24);
                r.darkExpected = mean(h < mod(onH - offH, 24)) * r.hours;
            end
        end
        info(end + 1) = r; %#ok<AGROW>
        flags = {};
        if ~isempty(msg), flags{end + 1} = msg; end %#ok<AGROW>
        if any(strcmp(nameDup, S.name)), flags{end + 1} = 'name used twice'; end %#ok<AGROW>
        if any(strcmp(outDup, lower(S.outFolder))), flags{end + 1} = 'results folder used twice'; end %#ok<AGROW>
        if r.ok && isnan(r.start), flags{end + 1} = 'no start time (sheet or file name)'; end %#ok<AGROW>
        if r.ok && isfinite(r.darkExpected) && abs(r.darkMeasured - r.darkExpected) > max(1, 0.15 * r.hours)
            flags{end + 1} = 'dark hours differ from the schedule'; %#ok<AGROW>
        end
        hardBad = ~r.ok || any(strcmp(nameDup, S.name)) || any(strcmp(outDup, lower(S.outFolder)));
        bad = bad || hardBad;
        if verbose
            if isnan(r.start), st = '?'; else, st = datestr(r.start, 'yyyy-mm-dd HH:MM'); end
            fprintf('  %-28s %6d %-17s %7.1f %10s %13.1f %13.1f', S.name, r.nVideos, st, r.hours, ...
                    sprintf('%dx%d', r.size(2), r.size(1)), r.darkMeasured, r.darkExpected);
            if ~isempty(flags), fprintf('  <- %s', strjoin(flags, '; ')); end
            fprintf('\n');
        end
    end
    if verbose
        fprintf(['  dark h (img) = hours that look dark in 48 sampled frames (about +-%.1f h);\n', ...
                 '  dark h (sch) = expected from the lights-off/on times and the start time.\n'], ...
                max([info.hours]) / 48);
    end
    if bad
        error('prepSessions:sheet', 'Fix the sheet first (missing folders or duplicate names/results folders).');
    end
end


% =========================================================================
% 2. setups
% =========================================================================
function G = groupSetups(T, info, opt)
    n = numel(T);
    G.names = {T.name}; G.setup = zeros(n, 1); G.shift = zeros(n, 2); G.sim = nan(n, 1);
    G.isRef = false(n, 1); G.image = {info.image}; G.closest = nan(n, 3);   % setup, similarity, shift
    refs = [];
    for s = 1:n
        best = 0; bs = [0 0]; bsim = -Inf;
        for r = refs
            if ~isequal(info(r).size, info(s).size), continue; end
            [d, sim] = imgShift(info(r).image, info(s).image, 2 * opt.MaxShift);
            if sim > bsim, bsim = sim; bs = d; best = r; end
        end
        if best > 0, G.closest(s, :) = [G.setup(best), bsim, norm(bs)]; end
        if best > 0 && bsim >= opt.MinSimilarity && norm(bs) <= opt.MaxShift
            G.setup(s) = G.setup(best); G.shift(s, :) = bs; G.sim(s) = bsim;
        else
            refs(end + 1) = s; %#ok<AGROW>
            G.setup(s) = numel(refs); G.isRef(s) = true; G.sim(s) = 1;
        end
    end
    fprintf('\n=== CAMERA SETUPS ===\n');
    printSetups(G);
    if opt.Accept, return; end
    showSetups(G);
    a = input(['  Accept? Enter = yes, or type a setup number per session, e.g. [1 1 1 2 2 2 3]: '], 's');
    if isempty(strtrim(a)), closeFig('Camera setups'); return; end
    v = str2num(a); %#ok<ST2NM>
    if numel(v) ~= n, error('prepSessions:setups', 'Give %d numbers.', n); end
    G.setup = v(:); G.isRef(:) = false; G.shift(:) = 0; G.sim(:) = NaN;
    for g = unique(G.setup)'
        m = find(G.setup == g); G.isRef(m(1)) = true; G.sim(m(1)) = 1;
        for k = reshape(m(2:end), 1, [])               % (a setup with one session: no loop)
            if ~isequal(info(m(1)).size, info(k).size)
                error('prepSessions:size', '%s and %s have different image sizes: they cannot share a setup.', ...
                      G.names{m(1)}, G.names{k});
            end
            [G.shift(k, :), G.sim(k)] = imgShift(info(m(1)).image, info(k).image, 2 * opt.MaxShift);
        end
    end
    printSetups(G);
    closeFig('Camera setups');
end


function G = alignSetups(G, T)
% keep only the sessions of T (in T's order); a dropped reference is
% replaced by the next session of its setup (shifts re-based).
    keep = cellfun(@(x) find(strcmp(G.names, x), 1), {T.name}, 'UniformOutput', false);
    if any(cellfun(@isempty, keep))
        error('prepSessions:newsession', 'New sessions in the sheet: run the ''setup'' step (with ''Regroup'', true).');
    end
    keep = [keep{:}];
    fn = {'setup', 'shift', 'sim', 'isRef'};
    G.names = G.names(keep); G.image = G.image(keep);
    for i = 1:numel(fn), G.(fn{i}) = G.(fn{i})(keep, :); end
    for g = unique(G.setup)'
        m = find(G.setup == g);
        if ~any(G.isRef(m))
            G.isRef(m(1)) = true; G.shift(m, :) = G.shift(m, :) - G.shift(m(1), :);
        end
    end
end


function printSetups(G)
    fprintf('  %-28s %5s %12s %10s\n', 'session', 'setup', 'shift (px)', 'similarity');
    for s = 1:numel(G.names)
        if G.isRef(s), sh = 'reference'; else, sh = sprintf('%+d, %+d', round(G.shift(s, 1)), round(G.shift(s, 2))); end
        fprintf('  %-28s %5d %12s %10.2f', G.names{s}, G.setup(s), sh, G.sim(s));
        if isfield(G, 'closest') && G.isRef(s) && isfinite(G.closest(s, 1))
            fprintf('   (new setup: closest is setup %d, similarity %.2f, shift %.0f px)', G.closest(s, :));
        end
        fprintf('\n');
    end
    fprintf('  shift = camera movement relative to the setup''s reference (x, y); similarity 1 = identical.\n');
end


function showSetups(G)
    n = numel(G.names); c = ceil(sqrt(n)); r = ceil(n / c);
    figure('Name', 'Camera setups', 'NumberTitle', 'off', 'Color', 'w');
    for s = 1:n
        subplot(r, c, s);
        im = G.image{s};
        if isempty(im), continue; end
        imshow(im, [prctile_(im(:), 1), prctile_(im(:), 99.5)]);
        title(sprintf('%s\nsetup %d', G.names{s}, G.setup(s)), 'Interpreter', 'none', 'FontSize', 8);
    end
    drawnow;
end


function [d, sim] = imgShift(A, B, maxS)
% Shift d = [dx dy] so that B(y + dy, x + dx) ~ A(y, x); similarity =
% correlation of the edge images after the shift.
    if nargin < 3, maxS = 80; end
    ea = edgeImg(A); eb = edgeImg(B);
    [h, w] = size(ea);
    win = hannWin(h) * hannWin(w)';
    ea = (ea - mean(ea(:))) .* win; eb = (eb - mean(eb(:))) .* win;
    c = real(ifft2(fft2(eb) .* conj(fft2(ea))));          % plain cross-correlation (robust to noise)
    sy = [0:h - 1] - h * ((0:h - 1) > h / 2); sx = [0:w - 1] - w * ((0:w - 1) > w / 2);
    [SX, SY] = meshgrid(sx, sy);
    c(abs(SX) > maxS | abs(SY) > maxS) = -Inf;          % only plausible camera shifts
    [~, i] = max(c(:));
    d = [SX(i), SY(i)]; dx = d(1); dy = d(2);
    % similarity on the overlap
    ya = max(1, 1 - dy):min(h, h - dy); xa = max(1, 1 - dx):min(w, w - dx);
    a = ea(ya, xa); b = eb(ya + dy, xa + dx);
    a = a(:) - mean(a(:)); b = b(:) - mean(b(:));
    sim = sum(a .* b) / sqrt(sum(a .^ 2) * sum(b .^ 2) + eps);
end


function e = edgeImg(A)
    A = double(A);
    k = exp(-((-6:6) .^ 2) / (2 * 2 ^ 2)); k = k / sum(k);
    A = conv2(k, k, A, 'same');
    [gx, gy] = gradient(A);
    e = hypot(gx, gy);
end


function w = hannWin(n)
    w = 0.5 - 0.5 * cos(2 * pi * (0:n - 1)' / max(n - 1, 1));
end


% =========================================================================
% 3. circle
% =========================================================================
function roi = askCircle(img, old, label, S)
% Shows the session's image for drawing the dish circle. Keys before drawing:
%   D  least-exposed frames of the session (for an overexposed light phase)
%   E  enhance contrast (local histogram equalisation) on/off
%   ENTER  draw (or keep the saved circle)
    if nargin < 4, S = []; end
    imgs = {img}; names = {'light-phase median'}; cur = 1; enh = false;
    if isSaturated(img)
        fprintf('  The light-phase image is overexposed; showing the least-exposed frames instead.\n');
        [alt, ok] = leastExposed(S);
        if ok, imgs{2} = alt; names{2} = 'least-exposed frames'; cur = 2; end
    end
    fig = figure('Name', ['Dish circle: ', label], 'NumberTitle', 'off');
    th = linspace(0, 2 * pi, 200);
    while true
        showIt(imgs{cur}, enh); hold on
        if ~isempty(old), plot(old(1) + old(3) * cos(th), old(2) + old(3) * sin(th), 'y', 'LineWidth', 1.5); end
        keys = 'D = least-exposed frames, E = contrast';
        if ~isempty(old)
            title({[label, ': saved circle (yellow) on ', names{cur}], ['ENTER keep it, R draw a new one; ', keys]}, 'Interpreter', 'none');
        else
            title({[label, ': ', names{cur}], ['ENTER to draw the circle; ', keys]}, 'Interpreter', 'none');
        end
        k = lower(waitKey(fig));
        if isequal(k, 'd')
            if numel(imgs) < 2
                [alt, ok] = leastExposed(S);
                if ok, imgs{2} = alt; names{2} = 'least-exposed frames'; else, fprintf('  (could not read frames)\n'); end
            end
            if numel(imgs) == 2, cur = 3 - cur; end
            continue
        elseif isequal(k, 'e')
            enh = ~enh; continue
        elseif ~isempty(old) && ~isequal(k, 'r')
            roi = old; close(fig); return
        end
        break
    end
    hold off; showIt(imgs{cur}, enh); hold on
    title({[label, ': drag a circle on the dish (water area),'], 'adjust it, then double-click inside it'}, 'Interpreter', 'none');
    h = drawcircle('Color', 'y');
    wait(h);
    roi = [h.Center, h.Radius];
    close(fig);
end


function showIt(im, enh)
    im = double(im);
    if enh
        lo = prctile_(im(:), 0.5); hi = prctile_(im(:), 99.5);
        im = adapthisteq(min(1, max(0, (im - lo) / max(hi - lo, eps))), 'ClipLimit', 0.02);
        imshow(im);
    else
        imshow(im, [prctile_(im(:), 1), max(prctile_(im(:), 99.5), prctile_(im(:), 1) + 1)]);
    end
end


function tf = isSaturated(im)
% more than a third of the image at (or within 2% of) its maximum
    im = double(im); mx = max(im(:));
    tf = mean(im(:) >= 0.98 * mx) > 0.33;
end


function [im, ok] = leastExposed(S)
% median of the 8 least-exposed of 24 frames spread over the session
    im = []; ok = false;
    if isempty(S), return; end
    try
        L = aviDir(S.videos); vids = fullfile({L.folder}, {L.name});
        nf = cellfun(@videoFrames, vids); cum = [0, cumsum(nf)];
        gi = unique(round(linspace(1, cum(end), 24)));
        F = cell(1, numel(gi)); sat = zeros(1, numel(gi));
        for j = 1:numel(gi)
            k = find(cum < gi(j), 1, 'last');
            f = double(gray(readFrameSafe(vids{k}, gi(j) - cum(k))));
            F{j} = f; sat(j) = mean(f(:) >= 250) + median(f(:)) / 1e4;
        end
        [~, o] = sort(sat); o = o(1:min(8, numel(o)));
        im = median(cat(3, F{o}), 3); ok = true;
    catch err
        fprintf('  (least-exposed frames: %s)\n', err.message);
    end
end


function k = waitKey(fig)
    k = '';
    figure(fig);
    while isvalid(fig)
        w = waitforbuttonpress;
        if w == 1, k = get(fig, 'CurrentCharacter'); break; end
    end
    if double(k) == 13, k = ''; end
end


% =========================================================================
% 4. excluded areas
% =========================================================================
function d = sessionDots(S, redo)
    f = fullfile(S.outFolder, 'prep_dots.mat');
    sf = fullfile(S.outFolder, 'seeds.mat');
    if exist(f, 'file') && exist(sf, 'file')
        a1 = dir(f); a2 = dir(sf);
        if a2.datenum > a1.datenum, redo = true; end    % seeds changed the analysis circle
    end
    if exist(f, 'file') && ~redo
        tmp = load(f); d = tmp.d;
        fprintf('  %-28s detections from %s\n', S.name, f);
        return
    end
    fprintf('  %-28s detections in 120 sampled frames ...\n', S.name);
    a = sessionArgs(S);
    d = groupActivity(S.videos, a{:}, 'Prep', 'dots');
    save(f, 'd');
end


function h = hotSpots(d, opt)
% [x y phase nFrames]: places with detections in >= HotFraction of a
% phase's frames (cells of 8 px, neighbouring cells pooled).
    h = zeros(0, 4);
    if isempty(d.dots), return; end
    cs = 8;
    sz = ceil(d.imageSize / cs) + 2;
    for ph = [0 1]
        nf = d.nFrames(ph + 1);
        if nf < 5, continue; end
        q = d.dots(d.dots(:, 3) == ph, :);
        if isempty(q), continue; end
        cx = floor(q(:, 1) / cs) + 1; cy = floor(q(:, 2) / cs) + 1;
        % frames with a detection in each cell (a frame counts once)
        key = unique([cy, cx, q(:, 4)], 'rows');
        M = accumarray(key(:, 1:2), 1, sz);
        M3 = conv2(M, ones(3), 'same');                          % neighbouring cells
        thr = max(opt.HotMin, opt.HotFraction * nf);
        [lab, nl] = bwlabel(M3 >= thr, 8);                       % one spot per patch of hot cells
        for i = 1:nl
            [yy, xx] = find(lab == i); w = M3(lab == i);
            h(end + 1, :) = [(sum(xx .* w) / sum(w) - 0.5) * cs, (sum(yy .* w) / sum(w) - 0.5) * cs, ph, max(w)]; %#ok<AGROW>
        end
    end
end


function polys = askPolys(img, roi, auto, pooled, hotS, old, label, viewFn)
    if nargin < 8, viewFn = []; end
    sugg = zeros(0, 3);                                  % suggested exclusions: x y radius
    lo = prctile_(img(:), 0.5); hi = prctile_(img(:), 99.5);
    d = min(max((img - lo) / max(hi - lo, eps), 0), 1);
    rgb = repmat(d, [1 1 3]);
    r = rgb(:, :, 1); r(auto) = min(1, r(auto) * 0.5 + 0.5); rgb(:, :, 1) = r;
    fig = figure('Name', ['Excluded areas: ', label], 'NumberTitle', 'off', 'Units', 'normalized', ...
                 'Position', [0.05 0.05 0.85 0.85]);
    imshow(rgb, 'InitialMagnification', 'fit'); hold on
    th = linspace(0, 2 * pi, 200);
    plot(roi(1) + roi(3) * cos(th), roi(2) + roi(3) * sin(th), 'y--');
    if ~isempty(pooled)
        dk = pooled(:, 3) == 0;
        plot(pooled(dk, 1), pooled(dk, 2), '.', 'Color', [0.3 0.6 1], 'MarkerSize', 8);
        plot(pooled(~dk, 1), pooled(~dk, 2), '.', 'Color', [1 0.6 0.1], 'MarkerSize', 8);
    end
    if ~isempty(hotS)
        hRing = plot(hotS(:, 1), hotS(:, 2), 'mo', 'MarkerSize', 16, 'LineWidth', 1.5);
        if ~isempty(viewFn)
            % score every hot spot: is the thing still there when nothing is detected?
            fprintf('  Scoring %d hot spots (reading the sampled frames once)...\n', size(hotS, 1));
            [~, uq] = unique(round(hotS(:, 1:2) / 6), 'rows', 'stable'); hs = hotS(uq, :);
            col = {[0.9 0.1 0.1], [0.1 0.75 0.1], [1 0.85 0]};
            fprintf('  %8s %8s %8s %8s %10s  %s\n', 'x', 'y', 'detected', 'similar', 'remains', 'verdict');
            delete(hRing);
            for q = 1:size(hs, 1)
                sc = viewFn.score(hs(q, 1), hs(q, 2));
                c = col{sc.class};
                plot(hs(q, 1), hs(q, 2), 'o', 'Color', c, 'MarkerSize', 16, 'LineWidth', 2);
                fprintf('  %8.0f %8.0f %7.0f%% %8.2f %10.2f  %s\n', hs(q, 1), hs(q, 2), sc.share, sc.sim, sc.remain, sc.verdict);
                if sc.class == 1, sugg(end + 1, :) = [hs(q, 1:2), 9]; end %#ok<AGROW>
            end
            fprintf(['  rings: red = still there without a detection (fixed thing), green = animals, ', ...
                     'yellow = unsure.  Press A to exclude all red spots (small circles).\n']);
        end
    end
    polys = old;
    hp = gobjects(0);
    for q = 1:numel(polys), hp(q) = fill(polys{q}(:, 1), polys{q}(:, 2), 'r', 'FaceAlpha', 0.3, 'EdgeColor', 'r'); end
    while true
        title({label, ['Click corners of an area to EXCLUDE, ENTER closes it (Backspace = undo corner). ', ...
               'ENTER alone = done.  C = clear all areas.  V then click = LOOK at a spot.  A = exclude all red spots'], ...
               'dots blue/orange = detections dark/light;  rings: red = fixed thing, green = animals, yellow = unsure (magenta = not scored);  red tint = speaker/cable (automatic);  dashed = analysis circle'}, ...
              'Interpreter', 'none', 'FontSize', 9);
        x = []; y = []; hl = [];
        while true
            [xi, yi, btn] = ginput(1);
            if isempty(xi) || isempty(btn) || btn == 13, break; end
            if btn == 8 && ~isempty(x), x(end) = []; y(end) = [];
            elseif btn == double('c') || btn == double('C')
                delete(hp(isvalid(hp))); hp = gobjects(0); polys = {}; x = []; y = [];
                fprintf('  all areas cleared\n');
            elseif (btn == double('v') || btn == double('V')) && ~isempty(viewFn)
                title('Click the spot you want to look at', 'FontSize', 11);
                [xv, yv] = ginput(1);
                if ~isempty(xv)
                    viewFn.view(xv, yv);
                    figure(fig);
                end
            elseif (btn == double('a') || btn == double('A')) && ~isempty(sugg)
                ang = linspace(0, 2 * pi, 13)'; ang(end) = [];
                for q = 1:size(sugg, 1)
                    pq = [sugg(q, 1) + sugg(q, 3) * cos(ang), sugg(q, 2) + sugg(q, 3) * sin(ang)];
                    hp(end + 1) = fill(pq(:, 1), pq(:, 2), 'r', 'FaceAlpha', 0.3, 'EdgeColor', 'r'); %#ok<AGROW>
                    polys{end + 1} = pq; %#ok<AGROW>
                end
                fprintf('  excluded %d red spot(s) (C clears all areas)\n', size(sugg, 1));
                sugg = zeros(0, 3);
            elseif btn ~= 8
                x(end + 1) = xi; y(end + 1) = yi; %#ok<AGROW>
            end
            if ~isempty(hl) && all(isvalid(hl)), delete(hl); end
            hl = plot(x, y, 'r-o', 'LineWidth', 1.5, 'MarkerSize', 6, 'MarkerFaceColor', 'r');
        end
        if ~isempty(hl) && all(isvalid(hl)), delete(hl); end
        if numel(x) < 3, break; end
        hp(end + 1) = fill(x, y, 'r', 'FaceAlpha', 0.3, 'EdgeColor', 'r'); %#ok<AGROW>
        polys{end + 1} = [x(:), y(:)]; %#ok<AGROW>
    end
    if isvalid(fig), close(fig); end
    fprintf('  %s: %d area(s)\n', label, numel(polys));
end


function D = spotData(x, y, pooled, dots, G, T, FC, nDet, nNone)
% Crops (61 x 61 px, brightness-normalised) of the place (x, y): from up to
% nDet sampled frames with a detection within 8 px, and up to nNone frames
% without one, per phase, from the same sessions. Frames are read once and
% kept in FC (shared by all spots of a setup).
    rad = 8; half = 30;
    idx = find(hypot(pooled(:, 1) - x, pooled(:, 2) - y) <= rad);
    D.items = zeros(0, 4); D.crops = {}; D.labels = {}; D.nHit = 0; D.nFr = 0; D.rad = rad;
    if isempty(idx), return; end
    pick = idx(round(linspace(1, numel(idx), min(nDet, numel(idx)))));
    items = [pooled(pick, 4), pooled(pick, 5), ones(numel(pick), 1)];
    for k = unique(pooled(idx, 4))'
        d = dots{k}; if ~isfield(d, 'frames'), continue; end
        hit = unique(pooled(idx(pooled(idx, 4) == k), 5));
        D.nHit = D.nHit + numel(hit); D.nFr = D.nFr + numel(d.frames);
        for ph = [0 1]
            cand = setdiff(find((d.brightness >= d.phaseThreshold) == ph), hit);
            cand = cand(round(linspace(1, numel(cand), min(nNone, numel(cand)))));
            items = [items; repmat(k, numel(cand), 1), cand(:), zeros(numel(cand), 1)]; %#ok<AGROW>
        end
    end
    D.items = [items, nan(size(items, 1), 1)];
    D.crops = cell(size(items, 1), 1); D.labels = D.crops;
    for q = 1:size(items, 1)
        k = items(q, 1); j = items(q, 2); d = dots{k};
        if ~isfield(d, 'frames'), D.labels{q} = 'no frame index (rerun ''RedoDots'', true)'; continue; end
        f = cachedFrame(FC, T, G.names{k}, d.frames(j));
        cx = round(x + G.shift(k, 1)); cy = round(y + G.shift(k, 2));
        r1 = max(1, cy - half):min(size(f, 1), cy + half); c1 = max(1, cx - half):min(size(f, 2), cx + half);
        D.crops{q} = double(f(r1, c1)) / max(median(double(f(:))), 1);
        ph = double(d.brightness(j) >= d.phaseThreshold); D.items(q, 4) = ph;
        D.labels{q} = sprintf('%s%s %s %.1f h', ternary_(items(q, 3) == 1, '', 'NONE: '), ...
                              strrep(G.names{k}, '_', '-'), ternary_(ph == 1, 'light', 'dark'), d.frameTimes(j) / 3600);
    end
    % noise floor: the same darkness measure on plain patches (crop corners)
    nz = [];
    for q = find(items(:, 3) == 0)'
        c = D.crops{q};
        if isempty(c) || any(size(c) < 61), continue; end
        for cc = {c(1:25, 1:25), c(1:25, end - 24:end), c(end - 24:end, 1:25), c(end - 24:end, end - 24:end)}
            w = cc{1}; [gx, gy] = meshgrid(1:25, 1:25); r = hypot(gx - 13, gy - 13);
            inner = sort(w(r <= 8)); ring = w(r >= 10);
            nz(end + 1) = mean(ring) - mean(inner(1:min(15, numel(inner)))); %#ok<AGROW>
        end
    end
    D.noise = []; if ~isempty(nz), D.noise = median(nz); end
end


function f = cachedFrame(FC, T, name, gf)
    key = sprintf('%s#%d', name, gf);
    if isKey(FC, key), f = FC(key); return; end
    vk = ['vids#' name];
    if ~isKey(FC, vk)
        S = T(strcmp({T.name}, name));
        L = aviDir(S.videos); vids = fullfile({L.folder}, {L.name});
        FC(vk) = {vids, [0, cumsum(cellfun(@videoFrames, vids))]};
    end
    vc = FC(vk); vids = vc{1}; cum = vc{2};
    kv = find(cum < gf, 1, 'last');
    f = uint8(min(255, max(0, gray(readFrameSafe(vids{kv}, gf - cum(kv))))));
    FC(key) = f;
end


function sc = spotScore(x, y, pooled, dots, G, T, FC)
    D = spotData(x, y, pooled, dots, G, T, FC, 12, 20);
    sc = scoreFromData(D);
end


function sc = scoreFromData(D)
% sim    = how alike the detections look (centre 21 x 21, mean correlation)
% remain = centre darkness without a detection / with one (same phase):
%          ~1 the dark thing is always there (fixed), ~0 it comes and goes
    sc.share = 100 * D.nHit / max(D.nFr, 1); sc.sim = NaN; sc.remain = NaN;
    sc.noiseFloor = 0;
    if isfield(D, 'noise') && ~isempty(D.noise), sc.noiseFloor = D.noise; end
    best = -1;
    for ph = [0 1]
        isD = D.items(:, 3) == 1 & D.items(:, 4) == ph & ~cellfun(@isempty, D.crops);
        isN = D.items(:, 3) == 0 & D.items(:, 4) == ph & ~cellfun(@isempty, D.crops);
        if sum(isD) < 3 || sum(isD) <= best, continue; end
        best = sum(isD);
        cD = cellfun(@centreDark, D.crops(isD)); cN = cellfun(@centreDark, D.crops(isN));
        if numel(cN) >= 3 && median(cD) > 0
            % noise alone makes the darkest pixels a little dark: subtract
            % what an empty patch of this session gives
            sc.remain = max(0, median(cN) - sc.noiseFloor) / max(median(cD) - sc.noiseFloor, eps);
            sc.remain = min(sc.remain, 1.5);
        end
        V = [];
        for q = find(isD)'
            c = D.crops{q}; cc = round(size(c) / 2);
            w = c(max(1, cc(1) - 10):min(end, cc(1) + 10), max(1, cc(2) - 10):min(end, cc(2) + 10));
            if numel(w) ~= 441, continue; end
            w = w(:) - mean(w(:)); V(:, end + 1) = w / max(norm(w), eps); %#ok<AGROW>
        end
        if size(V, 2) >= 3, C = V' * V; sc.sim = mean(C(~eye(size(C)))); end
    end
    if isnan(sc.remain) && sc.share >= 80 && sc.sim >= 0.7
        sc.class = 1; sc.verdict = 'detected almost always and looks the same each time: a fixed thing -> exclude';
    elseif isnan(sc.remain)
        sc.class = 3; sc.verdict = 'unsure: too few frames to compare';
    elseif sc.remain >= 0.6
        sc.class = 1; sc.verdict = 'still there without a detection: a fixed thing -> exclude';
    elseif sc.remain <= 0.3
        sc.class = 2; sc.verdict = 'gone without a detection: animals -> keep';
    else
        sc.class = 3; sc.verdict = 'in between: look at it (V)';
    end
end


function v = centreDark(c)
% how much darker the darkest part of the spot (the darkest 15 px within 8 px
% of the centre: a detection can lie anywhere in that circle) is than the
% ring 12-24 px around it
    [gx, gy] = meshgrid(1:size(c, 2), 1:size(c, 1)); cc = size(c) / 2 + 0.5;
    r = hypot(gx - cc(2), gy - cc(1));
    inner = sort(c(r <= 8));
    v = mean(c(r >= 12 & r <= 24)) - mean(inner(1:min(15, numel(inner))));
end

function showSpot(x, y, pooled, dots, G, T, FC)
% What is detected at (x, y)? Up to 12 crops with a detection (red) and 4
% without (blue), with both scores.
    D = spotData(x, y, pooled, dots, G, T, FC, 12, 20);
    if isempty(D.crops), fprintf('  no detections within 8 px of (%.0f, %.0f)\n', x, y); return; end
    sc = scoreFromData(D);
    show = [find(D.items(:, 3) == 1); find(D.items(:, 3) == 0)];
    nD = sum(D.items(:, 3) == 1); nN = find(D.items(:, 3) == 0);
    show = [show(1:nD); nN(round(linspace(1, numel(nN), min(4, numel(nN)))))];
    f2 = figure('Name', sprintf('What is detected at (%.0f, %.0f)?', x, y), 'NumberTitle', 'off', 'Color', 'w');
    n = numel(show); nc = 4; nr = ceil(n / nc); rad = D.rad;
    for qq = 1:n
        q = show(qq); ax = subplot(nr, nc, qq, 'Parent', f2);
        if isempty(D.crops{q}), axis(ax, 'off'); title(ax, D.labels{q}, 'FontSize', 7); continue; end
        c = D.crops{q}; lo = prctile_(c(:), 1); hi = prctile_(c(:), 99.5);
        imshow(c, [lo, max(hi, lo + eps)], 'Parent', ax); hold(ax, 'on');
        cc = size(c) / 2;
        plot(ax, cc(2) + rad * cos(linspace(0, 2 * pi, 40)), cc(1) + rad * sin(linspace(0, 2 * pi, 40)), ...
             '-', 'Color', ternary_(D.items(q, 3) == 1, [1 0.2 0.2], [0.2 0.8 1]));
        title(ax, D.labels{q}, 'FontSize', 7, 'Interpreter', 'none');
    end
    sgtitle(f2, {sprintf('red = detection here (%d of %d sampled frames, %.0f%%); blue = frames WITHOUT a detection', ...
             D.nHit, D.nFr, sc.share), sprintf('detections alike: %.2f;  darkness that remains without a detection: %.2f  ->  %s', ...
             sc.sim, sc.remain, sc.verdict)}, 'FontSize', 9);
    fprintf('  spot (%.0f, %.0f): detections in %.0f%% of sampled frames; alike %.2f; remains without detection %.2f: %s\n', ...
            x, y, sc.share, sc.sim, sc.remain, sc.verdict);
end


function out = ternary_(c, a, b)
    if c, out = a; else, out = b; end
end


function savePolys(f, polys) %#ok<INUSD>
    save(f, 'polys');
end


% =========================================================================
% 5. seeds
% =========================================================================
function [nOwn, nForeign] = cleanSeeds(S)
% Remove seed frames from other sessions; count own frames [dark light].
    nOwn = [0 0]; nForeign = 0;
    f = fullfile(S.outFolder, 'seeds.mat');
    if ~exist(f, 'file'), return; end
    tmp = load(f);
    if ~isfield(tmp, 'S') || isempty(tmp.S), return; end
    L = aviDir(S.videos);
    [~, a] = cellfun(@fileparts, strrep({tmp.S.video}, '\', '/'), 'UniformOutput', false);
    [~, b] = cellfun(@fileparts, {L.name}, 'UniformOutput', false);
    own = ismember(lower(a), lower(b));
    for i = find(own)                                % frames cut off a cropped video
        j = find(strcmpi(b, a{i}), 1);
        n = videoFrames(fullfile(L(j).folder, L(j).name));
        if tmp.S(i).frame > n, own(i) = false; end
    end
    nForeign = sum(~own);
    if nForeign > 0
        Sx = tmp.S(~own); save(fullfile(S.outFolder, 'seeds_other_sessions.mat'), 'Sx');
        S = tmp.S(own); save(f, 'S'); %#ok<NASGU>
        tmp.S = tmp.S(own);
    end
    if ~isempty(tmp.S)
        ph = [tmp.S.phase];
        nOwn = [sum(ph == 0), sum(ph == 1)];
    end
end


% =========================================================================
% sheet reading (as in runSessions)
% =========================================================================
function args = sessionArgs(S)
    args = {'OutFolder', S.outFolder, 'Plot', false};
    if isfield(S, 'bodyScale') && ~isempty(S.bodyScale) && isnumeric(S.bodyScale) && isfinite(S.bodyScale) && S.bodyScale ~= 1
        args = [args, {'BodyScale', S.bodyScale}];
    end
    if isfield(S, 'nAnimals') && ~isempty(S.nAnimals) && isnumeric(S.nAnimals) && isfinite(S.nAnimals)
        args = [args, {'NAnimals', S.nAnimals}];
    end
    if isfield(S, 'excludeDark') && ~isempty(S.excludeDark) && isnumeric(S.excludeDark) && isfinite(S.excludeDark)
        args = [args, {'ExcludeDark', S.excludeDark}];
    end
    switch sheetPhase(S)
        case 'light', args = [args, {'PhaseThreshold', -Inf}];
        case 'dark',  args = [args, {'PhaseThreshold', Inf}];
    end
    if isfield(S, 'fps') && ~isempty(S.fps) && isnumeric(S.fps) && isfinite(S.fps)
        args = [args, {'FrameRate', S.fps}];
    end
    args = [args, groupArgs()];
end


function a = groupArgs(set)
% extra groupActivity arguments for every session ('GroupArgs')
    persistent A
    if nargin, A = set; end
    if isempty(A), A = {}; end
    a = A;
end


function T = readSessions(x)
    if ischar(x) || isstring(x)
        [~, ~, ext] = fileparts(char(x));
        if any(strcmpi(ext, {'.csv', '.txt'})), x = readtable(char(x), 'TextType', 'char', 'Delimiter', ',');
        else, x = readtable(char(x), 'TextType', 'char', 'Sheet', 1); end
    end
    if isa(x, 'table'), x = table2struct(x); end
    T = x(:)';
    need = {'name', 'group', 'videos', 'outFolder'};
    for k = 1:numel(need)
        if ~isfield(T, need{k}), error('prepSessions:column', 'Column ''%s'' missing.', need{k}); end
    end
    if ~isfield(T, 'startTime'), [T.startTime] = deal(''); end
    for s = 1:numel(T)
        fn = fieldnames(T);
        for k = 1:numel(fn)
            v = T(s).(fn{k});
            if ischar(v) || isstring(v), T(s).(fn{k}) = strtrim(char(v)); end
        end
        if isnumeric(T(s).name), T(s).name = sprintf('%g', T(s).name); end
        if isnumeric(T(s).group), T(s).group = sprintf('%g', T(s).group); end
    end
end


function d = toDatenum(v)
    if isempty(v), d = NaN; return; end
    if isnumeric(v), d = v; return; end
    if isa(v, 'datetime'), d = datenum(v); return; end
    v = strtrim(char(v));
    if isempty(v), d = NaN; return; end
    try, d = datenum(v, 'yyyy-mm-dd HH:MM:SS'); catch, d = datenum(v); end
end


function t = nameTime(name)
    tok = regexp(name, '(\d{8})[_-](\d{2})-(\d{2})', 'tokens', 'once');
    if isempty(tok), t = NaN; return; end
    t = datenum([tok{1}, tok{2}, tok{3}], 'yyyymmddHHMM');
end


% =========================================================================
% small helpers
% =========================================================================
function has = sessionPhases(S)
% [dark light]: which phases occur in the session (24 sampled frames)
    L = aviDir(S.videos);
    vids = fullfile({L.folder}, {L.name});
    nf = zeros(1, numel(vids));
    for k = 1:numel(vids)
        v = VideoReader(vids{k});
        nf(k) = videoFrames(vids{k});     % frames really readable
    end
    cum = [0, cumsum(nf)]; gi = unique(round(linspace(1, cum(end), 24))); b = zeros(1, numel(gi));
    for j = 1:numel(gi)
        k = find(cum < gi(j), 1, 'last');
        f = double(gray(readFrameSafe(vids{k}, gi(j) - cum(k)))); b(j) = median(f(:));
    end
    isL = phaseSplit(b);
    switch sheetPhase(S)
        case 'light', isL(:) = true;
        case 'dark',  isL(:) = false;
    end
    has = [any(~isL), any(isL)];
end


function isL = phaseSplit(b)
% light frames; one phase only if there is no clear light/dark difference
    s = sort(b(:)); best = Inf; thr = median(s);
    for i = 1:numel(s) - 1
        a = s(1:i); c = s(i + 1:end);
        v = sum((a - mean(a)) .^ 2) + sum((c - mean(c)) .^ 2);
        if v < best, best = v; thr = (s(i) + s(i + 1)) / 2; end
    end
    lo = []; hi = [];
    if any(b < thr), lo = median(b(b < thr)); end
    if any(b >= thr), hi = median(b(b >= thr)); end
    if isempty(lo) || isempty(hi) || hi < 1.25 * lo
        isL = repmat(median(b) >= 95, size(b));
    else
        isL = b >= thr;
    end
end


function g = gray(f)
    if size(f, 3) == 3, f = f(:, :, 1); end
    g = f;
end


function d = dupes(c)
    [u, ~, j] = unique(c);
    n = accumarray(j(:), 1);
    d = u(n > 1);
end


function names = sortNat(names)
    [~, o] = sort(lower(names)); names = names(o);
end


function ensureDir(f)
    if ~exist(f, 'dir'), mkdir(f); end
end


function closeFig(name)
    h = findobj('Type', 'figure', 'Name', name);
    if ~isempty(h), close(h); end
end


function v = prctile_(x, p)
    x = sort(x(isfinite(x))); if isempty(x), v = NaN; return; end
    v = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end


function h = clockH(x)
    if ischar(x) || isstring(x)
        v = sscanf(char(x), '%d:%d:%d'); v(end + 1:3) = 0; h = v(1) + v(2) / 60 + v(3) / 3600;
    else
        h = x;
    end
end

function ph = sheetPhase(S)
% sheet column 'phase': 'light' or 'dark' fixes the phase of the whole
% session (brightness is then not used); empty = from the image brightness
    ph = '';
    if ~isfield(S, 'phase'), return; end
    v = S.phase;
    if iscell(v), if isempty(v), return; end, v = v{1}; end
    if isstring(v), v = char(v); end
    if ~ischar(v), return; end
    v = lower(strtrim(v));
    if any(strcmp(v, {'light', 'dark'})), ph = v; end
end
