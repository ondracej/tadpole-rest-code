function A = sleapIndividuals(h5Folder, keptFolder, videos, varargin)
%SLEAPINDIVIDUALS  Per-animal analysis of identity-tracked SLEAP data:
%rest bouts, light/dark, responses to the light switches, group cohesion
%and rest synchrony.
%
%   A = sleapIndividuals(h5Folder, keptFolder, videos, 'StartTime', t0, ...)
%
%   h5Folder    SLEAP analysis .h5 files (identity-tracked), any subfolders
%   keptFolder  _kept.txt logs (keptFrames.bat) if SLEAP ran on decimated
%               videos, '' if it ran on the original videos
%   videos      the session's videos (folder, file or pattern, in order);
%               videos without .h5 are allowed (gaps)
%
%   What it does
%   1. Positions: each animal's body = mean of its tectum, eye and gut
%      points; time of every SLEAP frame from the original frame number.
%   2. Identities across files. If the tracks have proofread names that
%      are the same in every file (e.g. tadpole1..tadpole6), the names are
%      used: one animal per name for the whole session, across any gap.
%      Otherwise tracks of consecutive videos are linked by matching the
%      last positions of one file to the first of the next, and segments
%      separated by a gap are joined by body size (see 'LinkGapsBySize').
%      Size = median tectum-gut distance of each track ('SizeNodes'). With
%      names, sizes are used as a check: a file in which two names fit
%      better swapped is reported.
%   3. Identity swaps: a jump > 'MaxJumpPx' within one step cuts the track
%      there (the bout analysis never runs across a cut). Gaps of up to
%      'MaxGapS' are bridged; longer gaps end a bout.
%   4. Light and dark from the video images (brightness sampled every
%      minute), and the light switches seen in them.
%   5. Rest: speed over +-1 s (displacement from t-1 s to t+1 s / 2 s)
%      below 'RestSpeed' px/s; a rest bout = rest lasting >= 'MinBoutS'.
%      Per animal and phase: % time at rest, bouts per hour, median and
%      mean bout duration, longest bout, mean speed.
%   6. Switches: each animal's speed and rest from 30 min before to 30 min
%      after every lights-off / lights-on seen (1-min bins), and the
%      change from the 10 min before to the 10 min after.
%   7. Group: mean distance between animals and to the nearest neighbour,
%      at rest vs moving, per phase; rest synchrony per pair = time both
%      rest / time expected if independent, against a null of timelines
%      shifted by 5-30 min ('NShuffle' times).
%   Results: printed tables, figures, and an Excel file with one sheet per
%   table ('OutFile', default sleap_individuals.xlsx in the h5 folder).
%
%   Options
%     'StartTime'   date and time of the first video's first frame, e.g.
%                   '2019-07-23 11:09' (or a datenum / datetime); clock labels only
%     'BodyNodes'   default {'tectum','left eye','right eye','gut'}
%     'RestSpeed'   px/s (default 2: < 4 px in 2 s, as "still" elsewhere),
%                   or 'dip': the speed where a slow and a fast state are
%                   equally likely, from a two-component fit to the log
%                   speeds (all animals, light and dark pooled, so both
%                   phases get the same threshold)
%     'MinBoutS'    minimum rest bout, s (default 3)
%     'MaxJumpPx'   largest believable step between SLEAP frames (default 40)
%     'FrameRate'   real frames per second, if the video header is wrong (e.g.
%                   still frames taken at 2/s but saved as a 10-fps video)
%     'MaxGapS'     longest gap bridged, s (default 2)
%     'LinkPx'      max distance for linking tracks across files (default 40)
%     'LinkBy'      'auto' (names if every file has the same non-default
%                   track names, else position), 'names' or 'position'
%     'Exclude'     time windows to leave out, e.g. handling or adding the
%                   earphone: {'14:50', '15:50'} or several rows
%                   {'14:50', '15:50'; '02:00', '02:30'} (clock times; a window
%                   ending before it starts runs past midnight), or hours from
%                   the session start as an n-by-2 matrix [3.5 4.5]
%     'Phase'       'auto' (light/dark from the image brightness), or 'light' /
%                   'dark' to set the whole session to one phase
%     'MinPhaseMin' a darker (or brighter) stretch shorter than this, inside
%                   the recording, is not a light switch and keeps the
%                   surrounding phase (default 60 min; real phases last ~12 h).
%                   Stretches at the start or end of a recording are kept,
%                   since the recording may cut a real phase short.
%     'MinTrackFrac' tracks present in less than this fraction of a file's
%                   frames are ignored as fragments (default 0.02)
%     'SizeNodes'   two nodes whose distance is the body size
%                   (default {'tectum','gut'})
%     'SizeTol'     relative size difference still counted as the same
%                   animal (default 0.12)
%     'RenameTracks' known identity corrections, applied to the track names of
%                   a file before anything else: {filePattern, {name, trueName; ...}; ...}
%                   e.g. {'_006\.avi$', {'track_0','track_5'; 'track_1','track_2'; ...}}
%                   = in video 006 the track called track_0 is the animal called
%                   track_5 elsewhere (all renames of a file at once). Use with
%                   'FixSwaps', false when the corrections are checked by eye.
%     'FixSwaps'    names mode: in a file where two names fit the body sizes
%                   clearly better swapped, swap them (default true; every
%                   swap is printed and saved in the 'swaps fixed' sheet).
%                   Assumes the names are wrong for the whole file.
%     'LinkGapsBySize'  position mode: join segments across gaps by size
%                   when every animal's size matches one earlier animal
%                   within SizeTol and the next candidate is clearly
%                   further away (default true); otherwise new numbers
%     'PxPerMm'     pixels per mm (number, or the .mat from calibrateGrid);
%                   adds mm columns and prints speeds/distances in mm
%     'RestSpeedMm' rest threshold in mm/s (needs PxPerMm; overrides RestSpeed)
%     'NShuffle'    shuffles for the synchrony null (default 200)
%     'ShiftMinS', 'ShiftMaxS'  the null shifts one animal's rest timeline
%                   by 5-30 min (either direction): far enough to break
%                   moment-to-moment coupling, close enough to keep slow
%                   shared trends (time of night), which would otherwise
%                   count as synchrony
%     'OutFile'     Excel output
%     'Plot'        default true. Figures: overview (rest per animal, bouts,
%                   speed and step distributions), speed over time, and raw
%                   track snippets on the video image (one light, one dark)
%     'SnippetS'    length of the raw-track snippets, s (default 120)
%     'SnippetStart' [light dark] start of the snippets in hours from the
%                   session start (default: chosen automatically where all
%                   animals are tracked, away from the light switches)

    p = inputParser;
    p.addParameter('StartTime', NaN);
    p.addParameter('FrameRate', []);
    p.addParameter('BodyNodes', {'tectum', 'left eye', 'right eye', 'gut'});
    p.addParameter('RestSpeed', 2);
    p.addParameter('MinBoutS', 3);
    p.addParameter('MaxJumpPx', 40);
    p.addParameter('MaxGapS', 2);
    p.addParameter('LinkPx', 40);
    p.addParameter('NShuffle', 200);
    p.addParameter('ShiftMinS', 300);
    p.addParameter('ShiftMaxS', 1800);
    p.addParameter('LinkBy', 'auto');
    p.addParameter('MinTrackFrac', 0.02);
    p.addParameter('Phase', 'auto');
    p.addParameter('Exclude', {});
    p.addParameter('MinPhaseMin', 60);
    p.addParameter('SizeNodes', {'tectum', 'gut'});
    p.addParameter('SizeTol', 0.12);
    p.addParameter('LinkGapsBySize', true);
    p.addParameter('FixSwaps', true);
    p.addParameter('RenameTracks', {});
    p.addParameter('PxPerMm', []);
    p.addParameter('RestSpeedMm', []);
    p.addParameter('OutFile', '');
    p.addParameter('Plot', true);
    p.addParameter('SnippetS', 120);
    p.addParameter('SnippetStart', []);
    p.parse(varargin{:});
    opt = p.Results;
    if isempty(opt.OutFile), opt.OutFile = fullfile(h5Folder, 'sleap_individuals.xlsx'); end
    pxmm = readScale(opt.PxPerMm);
    opt.StartTime = parseStart(opt.StartTime);
    if ~isempty(opt.RestSpeedMm)
        if isnan(pxmm), error('sleapIndividuals:scale', 'RestSpeedMm needs PxPerMm.'); end
        opt.RestSpeed = opt.RestSpeedMm * pxmm;
    end
    if isnan(pxmm), uf = 1; un = 'px'; else, uf = 1 / pxmm; un = 'mm'; end
    if ~isnan(pxmm)
        fprintf('Scale %.2f px/mm\n', pxmm);
    end
    rng(1);

    % ---- videos, frame counts, times ---------------------------------------------
    L = aviDir(videos);
    vids = fullfile({L.folder}, {L.name});
    nV = numel(vids);
    if nV == 0, error('sleapIndividuals:videos', 'No videos found.'); end
    nF = zeros(1, nV); fps = nF;
    for k = 1:nV
        v = VideoReader(vids{k}); fps(k) = v.FrameRate;
        if ~isempty(opt.FrameRate), fps(k) = opt.FrameRate; end   % e.g. still frames saved at a nominal 10 fps
        nF(k) = videoFrames(vids{k});
    end
    tOff = [0, cumsum(nF(1:end - 1) ./ fps(1:end - 1))];          % s from session start
    H = indexFiles(h5Folder, '.h5', @(f) h5Key(f));
    K = struct();
    if ~isempty(keptFolder), K = indexFiles(keptFolder, '_kept.txt', @(f) keptKey(f)); end

    % ---- read tracks per video ----------------------------------------------------
    T = cell(1, nV);                       % per video: t (s), X, Y (frames x tracks)
    fprintf('Reading SLEAP files:\n');
    for k = 1:nV
        key = vidKey(vids{k});
        if ~isfield(H, key), continue; end
        [X, Y, trNames, trSize, Nd] = readBody(H.(key), opt.BodyNodes, opt.SizeNodes);
        for q = 1:size(opt.RenameTracks, 1)                 % checked identity corrections
            if isempty(regexp(L(k).name, opt.RenameTracks{q, 1}, 'once')) || isempty(trNames), continue; end
            map = opt.RenameTracks{q, 2}; newNames = trNames;
            for r = 1:size(map, 1)
                newNames(strcmp(trNames, map{r, 1})) = map(r, 2);
            end
            fprintf('  %s: track names corrected (%s)\n', L(k).name, strjoin(strcat(map(:, 1), '->', map(:, 2))', ', '));
            trNames = newNames;
        end
        nS = size(X, 1);
        if mean(any(isfinite(X), 2)) < 0.5             % e.g. tracking failed or wrong .h5
            fprintf('  %s: animals found in only %.0f%% of frames, file not used\n', L(k).name, ...
                    100 * mean(any(isfinite(X), 2)));
            continue
        end
        if isfield(K, key)
            kept = readKept(K.(key), fps(k));
            if numel(kept) ~= nS
                warning('sleapIndividuals:kept', '%s: %d kept frames but %d SLEAP frames; video skipped.', ...
                        L(k).name, numel(kept), nS);
                continue
            end
        elseif nS == nF(k)
            kept = (1:nS)';
        else
            warning('sleapIndividuals:nokept', '%s: %d SLEAP frames, video %d frames, no kept log; skipped.', ...
                    L(k).name, nS, nF(k));
            continue
        end
        T{k}.t = tOff(k) + (kept(:) - 1) / fps(k);
        T{k}.frac = mean(isfinite(X), 1);
        T{k}.nSlots = size(X, 2);
        keep = T{k}.frac >= opt.MinTrackFrac;
        T{k}.allNames = trNames; T{k}.allFrac = T{k}.frac;
        if ~isempty(trNames), trNames = trNames(keep); end
        X = X(:, keep); Y = Y(:, keep); Nd = Nd(:, :, keep); trSize = trSize(keep); T{k}.frac = T{k}.frac(keep);
        T{k}.X = X; T{k}.Y = Y; T{k}.N = Nd; T{k}.names = trNames; T{k}.size = trSize;
        full = mean(all(isfinite(X(:, any(isfinite(X), 1))), 2));
        T{k}.fullFrac = full;
    end

    % ---- identities ------------------------------------------------------------------
    used = find(~cellfun(@isempty, T));
    if isempty(used), error('sleapIndividuals:none', 'No SLEAP data matched the videos.'); end
    [useNames, why, isDefault] = namesUsable(T(used));
    TT = trackTable(T, used, L, opt.MinTrackFrac);
    switch lower(opt.LinkBy)
        case 'names'
            if ~useNames && ~isDefault
                error('sleapIndividuals:names', 'Track names cannot be used: %s', why);
            end
            if isDefault
                fprintf(['NOTE: the track names are SLEAP''s defaults (track_0, track_1 ...); they are used as ', ...
                         'identities because you asked for it. The size check below shows whether they are consistent.\n']);
            end
            useNames = true;
        case 'position', useNames = false;
        otherwise
            if ~useNames, fprintf('Track names not used: %s\n', why); end
    end
    if useNames
        allNames = {};
        for k = used, allNames = [allNames, T{k}.names(~ismember(T{k}.names, allNames))]; end %#ok<AGROW>
        allNames = natSort(allNames);
        for k = used, [~, g] = ismember(T{k}.names, allNames); T{k}.gid = g; end
        labels = allNames;
        fprintf('Identities from the track names: %s\n', strjoin(allNames, ', '));
        TF = table();
        if opt.FixSwaps
            [T, TF, fixNote] = fixSwaps(T, used, L, labels, opt.SizeTol, uf, un);
            fprintf('%s', fixNote);
        end
        nIn = cellfun(@(c) numel(c.names), T(used));
        if any(nIn ~= numel(allNames))
            fprintf('  files with fewer names than %d: %s\n', numel(allNames), strjoin({L(used(nIn ~= numel(allNames))).name}, ', '));
        end
        joinNote = '';
    else
        fprintf('Identities linked by position between consecutive files:\n');
        blocks = {}; cur = [];
        for k = 1:nV
            if isempty(T{k}), cur = []; continue; end
            nTr = size(T{k}.X, 2);
            if isempty(cur)
                cur = struct('videos', k, 'map', {{1:nTr}}, 'nAnimals', nTr);   % map: track -> animal
                blocks{end + 1} = cur; %#ok<AGROW>
                continue
            end
            prev = blocks{end};
            kp = prev.videos(end);
            if kp ~= k - 1 || T{k}.t(1) - T{kp}.t(end) > 5
                cur = struct('videos', k, 'map', {{1:nTr}}, 'nAnimals', nTr);
                blocks{end + 1} = cur; %#ok<AGROW>
                continue
            end
            [Pa, aIdx] = edgePositions(T{kp}, prev.map{end}, 'last');
            [Pb, ~] = edgePositions(T{k}, 1:nTr, 'first');
            m = zeros(1, nTr);
            [ia, ib] = greedyMatch(Pa, Pb, opt.LinkPx);
            m(ib) = aIdx(ia);
            unl = find(m == 0);                    % unmatched tracks: new animal numbers
            for u = unl, prev.nAnimals = prev.nAnimals + 1; m(u) = prev.nAnimals; end
            prev.videos(end + 1) = k; prev.map{end + 1} = m;
            blocks{end} = prev;
            if numel(ia) < min(sum(any(isfinite(Pa), 2)), sum(any(isfinite(Pb), 2)))
                fprintf('  %s: only %d tracks linked to the previous file\n', L(k).name, numel(ia));
            end
        end
        % sizes per block animal, then join blocks across gaps by size
        bs = cell(1, numel(blocks));
        for b = 1:numel(blocks)
            bl = blocks{b}; sz = cell(1, bl.nAnimals);
            for j = 1:numel(bl.videos)
                k = bl.videos(j);
                for tr = 1:numel(bl.map{j}), sz{bl.map{j}(tr)}(end + 1) = T{k}.size(tr); end
            end
            bs{b} = cellfun(@(v) median(v(isfinite(v))), sz);
            bs{b}(cellfun(@(v) ~any(isfinite(v)), sz)) = NaN;
        end
        [gmap, refSize, joinNote] = joinBySize(bs, opt.SizeTol, opt.LinkGapsBySize, L, blocks);
        for b = 1:numel(blocks)
            bl = blocks{b};
            for j = 1:numel(bl.videos), T{bl.videos(j)}.gid = gmap{b}(bl.map{j}); end
            fprintf('  segment %d: videos %s, animals %s\n', b, vrange(L, bl.videos), ...
                    strjoin(arrayfun(@(g) sprintf('A%d', g), gmap{b}, 'UniformOutput', false), ' '));
        end
        labels = arrayfun(@(g) sprintf('A%d', g), 1:numel(refSize), 'UniformOutput', false);
        if ~isempty(joinNote), fprintf('%s', joinNote); end
    end

    % ---- assemble: time x animal over the whole session -------------------------
    nA = numel(labels);
    t = []; X = zeros(0, nA); Y = X; NN = zeros(0, 8, nA);     % NN: tectum, gut, left eye, right eye (x, y)
    for k = used
        x = nan(numel(T{k}.t), nA); y = x; nn = nan(numel(T{k}.t), 8, nA);
        for tr = 1:numel(T{k}.gid)
            g = T{k}.gid(tr);
            if g < 1, continue; end
            x(:, g) = T{k}.X(:, tr); y(:, g) = T{k}.Y(:, tr); nn(:, :, g) = T{k}.N(:, :, tr);
        end
        t = [t; T{k}.t]; X = [X; x]; Y = [Y; y]; NN = [NN; nn]; %#ok<AGROW>
    end
    % identity swaps / tracking errors: cut implausible jumps
    dt = [Inf; diff(t)];
    jump = hypot([nan(1, nA); diff(X)], [nan(1, nA); diff(Y)]);
    dtm0 = median(diff(t));
    st = jump(isfinite(jump) & repmat(dt <= 1.5 * dtm0, 1, nA));
    if ~isempty(st)
        q = prctile_(st, 50); q90 = prctile_(st, 90); q99 = prctile_(st, 99);
        fprintf(['  Steps between SLEAP frames (%.2f s apart): median %.2f, 90%% %.2f, 99%% %.2f %s; ', ...
                 'limit %.2f %s (%.1f%% of steps above)\n'], dtm0, q * uf, q90 * uf, q99 * uf, un, ...
                opt.MaxJumpPx * uf, un, 100 * mean(st > opt.MaxJumpPx));
    end
    stepsAll = st;
    bad = jump > opt.MaxJumpPx * max(1, dt / dtm0);
    cuts = sum(bad(:));
    X(bad) = NaN; Y(bad) = NaN;
    [X, Y] = bridge(t, X, Y, opt.MaxGapS, opt.MaxJumpPx);
    % ---- excluded time windows (handling, objects added, ...) -------------------------
    exW = excludeWindows(opt.Exclude, opt.StartTime, t);
    for q = 1:size(exW, 1)
        m = t >= exW(q, 1) & t <= exW(q, 2);
        X(m, :) = NaN; Y(m, :) = NaN;
        fprintf('  Excluded %s-%s (%.0f min, %.1f%% of tracked samples)\n', clockStr(exW(q, 1), opt.StartTime), ...
                clockStr(exW(q, 2), opt.StartTime), (exW(q, 2) - exW(q, 1)) / 60, 100 * mean(m));
    end
    for a = 1:nA, NN(~isfinite(X(:, a)), :, a) = NaN; end         % body points only where the body is kept
    B = struct('videos', used, 't', t, 'X', X, 'Y', Y, 'N', NN, 'cuts', cuts, 'labels', {labels});
    fprintf('  %d animals, %.1f h tracked (%s), %d implausible jumps cut (%.2f%% of positions)\n', nA, ...
            numel(t) * median(diff(t)) / 3600, vrange(L, used), cuts, 100 * cuts / max(1, sum(isfinite(X(:)))));

    % ---- sizes per file and animal (identity check) ------------------------------
    [TZ, sizeNote] = sizeTable(T, used, L, labels, opt.SizeTol, pxmm, useNames);
    fprintf('%s', sizeNote);

    % ---- light / dark from the images ------------------------------------------------
    [phT, phV, thr, phB] = phaseTimeline(vids, nF, fps, tOff);
    switch lower(opt.Phase)
        case 'light', phV(:) = true; fprintf('Whole session set to light (''Phase'', ''light'').\n');
        case 'dark',  phV(:) = false; fprintf('Whole session set to dark (''Phase'', ''dark'').\n');
        otherwise
            % brief brightness changes inside the recording are not light switches
            [phV, merged] = mergeShortPhases(phT, phV, opt.MinPhaseMin * 60);
            for q = 1:size(merged, 1)
                m = phT >= merged(q, 1) & phT <= merged(q, 2);
                fprintf(['Brightness changed for only %.0f min (%s-%s; median brightness %.0f vs %.0f around it): ', ...
                         'not a light switch, kept as %s. If this was a real light change, use ''MinPhaseMin''.\n'], ...
                        (merged(q, 2) - merged(q, 1)) / 60, clockStr(merged(q, 1), opt.StartTime), ...
                        clockStr(merged(q, 2), opt.StartTime), median(phB(m)), median(phB(~m & phV == merged(q, 3))), ...
                        ternary(merged(q, 3) == 1, 'light', 'dark'));
            end
    end
    sw = switches(phT, phV);
    fprintf('Light/dark threshold %.0f (median brightness light %.0f, dark %.0f); switches seen:', thr, ...
            median(phB(phV == 1)), median(phB(phV == 0)));
    if isempty(sw), fprintf(' none'); end
    for q = 1:size(sw, 1)
        fprintf(' %s at %s', ternary(sw(q, 2) == 0, 'lights-off', 'lights-on'), clockStr(sw(q, 1), opt.StartTime));
    end
    fprintf('\n');
    if any(phV == 0) && any(phV == 1) && max(t) < phT(end)
        tr = [min(t) max(t)]; m = phT >= tr(1) & phT <= tr(2);
        if all(phV(m)) || ~any(phV(m))
            fprintf('  (all tracked time is %s)\n', ternary(all(phV(m)), 'light', 'dark'));
        end
    end

    % ---- per animal: speed, rest, bouts ---------------------------------------
    names = {'dark', 'light'};
    rowsA = {}; rowsBout = {}; boutsAll = {[], []};
    animalLabel = {};
    S = struct('t', {}, 'spd', {}, 'rest', {}, 'ph', {}, 'X', {}, 'Y', {});
    if ischar(opt.RestSpeed) || isstring(opt.RestSpeed)
        [opt.RestSpeed, dipNote] = speedDip(speed2s(B(1).t, B(1).X, B(1).Y), uf, un);
        fprintf('%s', dipNote);
    end
    fprintf('Rest threshold %.2f px/s', opt.RestSpeed);
    if ~isnan(pxmm), fprintf(' = %.3f mm/s', opt.RestSpeed / pxmm); end
    fprintf('\n');
    for b = 1:numel(B)
        t = B(b).t; X = B(b).X; Y = B(b).Y;
        ph = interp1(phT, double(phV), t, 'nearest', 'extrap');
        spd = speed2s(t, X, Y);
        rest = spd < opt.RestSpeed;
        rest(isnan(spd)) = false;
        valid = isfinite(spd);
        S(b) = struct('t', t, 'spd', spd, 'rest', rest, 'ph', ph, 'X', X, 'Y', Y);
        dtm = median(diff(t));
        for a = 1:size(X, 2)
            lab = B(b).labels{a}; animalLabel{end + 1} = lab; %#ok<AGROW>
            for phs = [0 1]
                m = valid(:, a) & ph == phs;
                if sum(m) * dtm < 600, continue; end              % < 10 min of data
                [bd, nb] = bouts(t, rest(:, a), valid(:, a) & ph == phs, opt.MinBoutS);
                hrs = sum(m) * dtm / 3600;
                rowsA(end + 1, :) = {lab, names{phs + 1}, hrs, 100 * mean(rest(m, a)), nb / hrs, ...
                                     medianOr(bd), meanOr(bd), maxOr(bd), mean(spd(m, a))}; %#ok<AGROW>
                boutsAll{phs + 1} = [boutsAll{phs + 1}; bd(:)];
                for q = 1:numel(bd), rowsBout(end + 1, :) = {lab, names{phs + 1}, bd(q)}; end %#ok<AGROW>
            end
        end
    end
    TA = mkTable(rowsA, 'VariableNames', {'animal', 'phase', 'hoursTracked', 'restPercent', 'boutsPerHour', ...
                     'medianBoutS', 'meanBoutS', 'longestBoutS', 'meanSpeedPxS'});
    fprintf('\nPER ANIMAL (rest = speed < %.3g %s/s over 2 s; bouts >= %g s; speed in %s/s)\n', ...
            opt.RestSpeed * uf, un, opt.MinBoutS, un);
    fprintf('  %-8s %-6s %7s %8s %9s %10s %9s %9s %9s\n', 'animal', 'phase', 'hours', 'rest %', 'bouts/h', ...
            'median s', 'mean s', 'longest', 'speed');
    for i = 1:height(TA)
        fprintf('  %-8s %-6s %7.1f %7.0f%% %9.1f %10.1f %9.1f %9.0f %9.2f\n', TA.animal{i}, TA.phase{i}, ...
                TA.hoursTracked(i), TA.restPercent(i), TA.boutsPerHour(i), TA.medianBoutS(i), TA.meanBoutS(i), ...
                TA.longestBoutS(i), TA.meanSpeedPxS(i) * uf);
    end
    % paired light/dark per animal
    an = unique(TA.animal);
    dl = nan(numel(an), 2); bl2 = dl;
    for i = 1:numel(an)
        for phs = 0:1
            r = strcmp(TA.animal, an{i}) & strcmp(TA.phase, names{phs + 1});
            if any(r), dl(i, phs + 1) = TA.restPercent(r); bl2(i, phs + 1) = TA.medianBoutS(r); end
        end
    end
    both = all(isfinite(dl), 2);
    if sum(both) >= 3
        fprintf(['\n  Animals with both phases: %d. Rest dark %.0f%% vs light %.0f%% (mean); ', ...
                 'dark higher in %d of %d animals (sign test p = %.2g)\n'], sum(both), mean(dl(both, 1)), ...
                mean(dl(both, 2)), sum(dl(both, 1) > dl(both, 2)), sum(both), signTest(dl(both, 1) - dl(both, 2)));
        fprintf('  Median bout dark %.1f s vs light %.1f s; longer in the dark in %d of %d animals (p = %.2g)\n', ...
                mean(bl2(both, 1), 'omitnan'), mean(bl2(both, 2), 'omitnan'), sum(bl2(both, 1) > bl2(both, 2)), ...
                sum(both), signTest(bl2(both, 1) - bl2(both, 2)));
    end
    for phs = [0 1]
        bd = boutsAll{phs + 1};
        if isempty(bd), continue; end
        fprintf('  %s: %d bouts, median %.1f s, 90th percentile %.1f s, longest %.0f s\n', names{phs + 1}, ...
                numel(bd), median(bd), prctile_(bd, 90), max(bd));
    end

    sp = S(1).spd(isfinite(S(1).spd));
    if ~isempty(sp)
        fprintf('  Speed (%s/s) percentiles 10/25/50/75: %.2f / %.2f / %.2f / %.2f; rest threshold %.2f\n', un, ...
                uf * prctile_(sp, 10), uf * prctile_(sp, 25), uf * prctile_(sp, 50), uf * prctile_(sp, 75), uf * opt.RestSpeed);
    end

    % sensitivity of the light/dark comparison to the rest threshold
    fac = [0.25 0.5 1 2 4];
    fprintf('  Rest threshold sensitivity (mean rest %% dark vs light; animals with less rest in the dark):\n');
    for f = fac
        th = f * opt.RestSpeed; rd = nan(1, size(S(1).spd, 2)); rl = rd;
        for a = 1:size(S(1).spd, 2)
            v = isfinite(S(1).spd(:, a));
            md = v & S(1).ph == 0; ml = v & S(1).ph == 1;
            if sum(md) > 100, rd(a) = 100 * mean(S(1).spd(md, a) < th); end
            if sum(ml) > 100, rl(a) = 100 * mean(S(1).spd(ml, a) < th); end
        end
        ok = isfinite(rd) & isfinite(rl);
        fprintf('    %6.2f %s/s: dark %3.0f%% vs light %3.0f%%; less in the dark in %d of %d (p = %.2g)\n', uf * th, un, ...
                mean(rd(ok)), mean(rl(ok)), sum(rd(ok) < rl(ok)), sum(ok), signTest(rd(ok) - rl(ok)));
    end

    % ---- identity-free group rest (same test as dlcGroupRest) -----------------
    % every detected animal: rest if SOME detection lies within RestSpeed*1 s
    % at t-1 s and at t+1 s; labels are not used, so swaps do not matter.
    gD = [0 0]; gR = [0 0];
    for k = 1:nV
        if isempty(T{k}), continue; end
        [nd, nr, tt] = groupRestCount(T{k}.t, T{k}.X, T{k}.Y, 1, opt.RestSpeed);
        phk = interp1(phT, double(phV), tt, 'nearest', 'extrap');
        for q = 1:size(exW, 1)                                    % honour 'Exclude' here too
            m = tt >= exW(q, 1) & tt <= exW(q, 2); nd(m) = 0; nr(m) = 0;
        end
        for phs = [0 1]
            m = phk == phs; gD(phs + 1) = gD(phs + 1) + sum(nd(m)); gR(phs + 1) = gR(phs + 1) + sum(nr(m));
        end
    end
    A.groupRest = 100 * gR ./ gD; A.groupRest(gD == 0) = NaN;
    txt = {'no data', 'no data'};
    for q = 1:2, if gD(q) > 0, txt{q} = sprintf('%.0f%%', A.groupRest(q)); end, end
    fprintf('  Identity-free group rest (any detection within %.2f %s 1 s before and after): dark %s, light %s\n', ...
            uf * opt.RestSpeed, un, txt{1}, txt{2});

    % ---- responses to the switches ----------------------------------------------
    rowsSw = {}; SW = struct('type', {}, 'time', {}, 'binCentreMin', {}, 'speed', {}, 'rest', {});
    edges = -30:1:30;
    for q = 1:size(sw, 1)
        ts = sw(q, 1); typ = ternary(sw(q, 2) == 0, 'lights-off', 'lights-on');
        spdM = []; restM = [];
        for b = 1:numel(S)
            if sum(abs(S(b).t - ts) <= 600 & S(b).t < ts) * median(diff(S(b).t)) < 300 || ...
               sum(abs(S(b).t - ts) <= 600 & S(b).t >= ts) * median(diff(S(b).t)) < 300, continue; end   % need tracking on both sides
            rel = (S(b).t - ts) / 60;
            for a = 1:size(S(b).spd, 2)
                sp = nan(1, numel(edges) - 1); rs = sp;
                for e = 1:numel(edges) - 1
                    m = rel >= edges(e) & rel < edges(e + 1) & isfinite(S(b).spd(:, a));
                    if sum(m) >= 20, sp(e) = mean(S(b).spd(m, a)); rs(e) = 100 * mean(S(b).rest(m, a)); end
                end
                spdM = [spdM; sp]; restM = [restM; rs]; %#ok<AGROW>
                pre = rel >= -10 & rel < 0; post = rel >= 0 & rel < 10;
                rowsSw(end + 1, :) = {typ, clockStr(ts, opt.StartTime), B(b).labels{a}, ...
                    mean(S(b).spd(pre & isfinite(S(b).spd(:, a)), a)), mean(S(b).spd(post & isfinite(S(b).spd(:, a)), a)), ...
                    100 * mean(S(b).rest(pre, a)), 100 * mean(S(b).rest(post, a))}; %#ok<AGROW>
            end
        end
        if isempty(spdM), continue; end
        SW(end + 1) = struct('type', typ, 'time', ts, 'binCentreMin', edges(1:end - 1) + 0.5, ...
                             'speed', spdM, 'rest', restM); %#ok<AGROW>
    end
    TS = mkTable(rowsSw, 'VariableNames', {'switch', 'time', 'animal', 'speedBefore10min', 'speedAfter10min', ...
                     'restBeforePercent', 'restAfterPercent'});
    if ~isempty(rowsSw)
        fprintf('\nLIGHT SWITCHES (10 min before vs after, per animal)\n');
        for q = 1:numel(SW)
            r = strcmp(TS.switch, SW(q).type) & strcmp(TS.time, clockStr(SW(q).time, opt.StartTime));
            d = TS.speedAfter10min(r) - TS.speedBefore10min(r);
            fprintf('  %-10s %s: speed %.2f -> %.2f %s/s (up in %d of %d animals, p = %.2g); rest %.0f%% -> %.0f%%\n', ...
                    SW(q).type, clockStr(SW(q).time, opt.StartTime), uf * mean(TS.speedBefore10min(r), 'omitnan'), ...
                    uf * mean(TS.speedAfter10min(r), 'omitnan'), un, sum(d > 0), sum(isfinite(d)), signTest(d), ...
                    mean(TS.restBeforePercent(r), 'omitnan'), mean(TS.restAfterPercent(r), 'omitnan'));
        end
    else
        fprintf('\nNo light switch with 10 min of tracking on both sides.\n');
    end

    % ---- group: cohesion and rest synchrony -------------------------------------
    rowsG = {}; rowsSync = {};
    for b = 1:numel(S)
        X = S(b).X; Y = S(b).Y; nA = size(X, 2);
        if nA < 2, continue; end
        for phs = [0 1]
            m = S(b).ph == phs;
            if sum(m) < 600, continue; end
            [md, nn] = groupDist(X(m, :), Y(m, :));
            restN = sum(S(b).rest(m, :), 2); valN = sum(isfinite(S(b).spd(m, :)), 2);
            allRest = restN >= 0.8 * valN & valN >= 2; anyMove = restN <= 0.2 * valN & valN >= 2;
            rowsG(end + 1, :) = {sprintf('block %d', b), names{phs + 1}, mean(md, 'omitnan'), mean(nn, 'omitnan'), ...
                mean(md(allRest), 'omitnan'), mean(md(anyMove), 'omitnan')}; %#ok<AGROW>
            % rest synchrony per pair against shifted timelines
            R = S(b).rest(m, :); V = isfinite(S(b).spd(m, :)); dtm = median(diff(S(b).t));
            minShift = round(opt.ShiftMinS / dtm); maxShift = round(opt.ShiftMaxS / dtm);
            for i = 1:nA - 1
                for j = i + 1:nA
                    ok = V(:, i) & V(:, j);
                    if sum(ok) < 600, continue; end
                    obs = mean(R(ok, i) & R(ok, j)); ex = mean(R(ok, i)) * mean(R(ok, j));
                    if ex == 0, continue; end
                    % null: shift one animal's rest timeline (within the time both are tracked)
                    ri = R(ok, i); rj = R(ok, j); n = numel(ri);
                    if n < 2 * maxShift + 10, continue; end
                    nullv = zeros(1, opt.NShuffle);
                    for s = 1:opt.NShuffle
                        rs = circshift(rj, (2 * (rand < 0.5) - 1) * (minShift + randi(max(1, maxShift - minShift))));
                        nullv(s) = mean(ri & rs) / ex;
                    end
                    rowsSync(end + 1, :) = {sprintf('block %d', b), names{phs + 1}, [B(b).labels{i} '-' B(b).labels{j}], ...
                        obs / ex, median(nullv), mean(nullv >= obs / ex)}; %#ok<AGROW>
                end
            end
        end
    end
    TG = mkTable(rowsG, 'VariableNames', {'block', 'phase', 'meanDistPx', 'nearestNeighbourPx', ...
                    'meanDistAllRestingPx', 'meanDistAllMovingPx'});
    TY = mkTable(rowsSync, 'VariableNames', {'block', 'phase', 'pair', 'restTogetherVsIndependent', ...
                    'nullMedian', 'pShifted'});
    if ~isempty(rowsG)
        fprintf('\nGROUP (distances in %s)\n', un);
        fprintf('  %-9s %-6s %10s %10s %16s %16s\n', 'block', 'phase', 'mean dist', 'nearest', 'all resting', 'all moving');
        for i = 1:height(TG)
            fprintf('  %-9s %-6s %10.1f %10.1f %16.1f %16.1f\n', TG.block{i}, TG.phase{i}, uf * TG.meanDistPx(i), ...
                    uf * TG.nearestNeighbourPx(i), uf * TG.meanDistAllRestingPx(i), uf * TG.meanDistAllMovingPx(i));
        end
    end
    if ~isempty(rowsSync)
        fprintf('\nREST SYNCHRONY (time both rest / expected if independent; 1 = independent)\n');
        for phs = names
            r = strcmp(TY.phase, phs{1});
            if ~any(r), continue; end
            fprintf('  %-6s %d pairs: median %.2f (shifted timelines %.2f); pairs above their null (p < 0.05): %d\n', ...
                    phs{1}, sum(r), median(TY.restTogetherVsIndependent(r)), median(TY.nullMedian(r)), ...
                    sum(TY.pShifted(r) < 0.05));
        end
    end

    % ---- quality per video ---------------------------------------------------------
    rowsQ = {};
    for k = 1:nV
        if isempty(T{k}), rowsQ(end + 1, :) = {L(k).name, 0, NaN}; continue; end %#ok<AGROW>
        rowsQ(end + 1, :) = {L(k).name, numel(T{k}.t), 100 * T{k}.fullFrac}; %#ok<AGROW>
    end
    TQ = mkTable(rowsQ, 'VariableNames', {'video', 'sleapFrames', 'percentFramesAllAnimals'});

    % ---- save ------------------------------------------------------------------------
    if ~isnan(pxmm)
        TA.meanSpeedMmS = TA.meanSpeedPxS / pxmm;
        if ~isempty(TS), TS.speedBefore10minMmS = TS.speedBefore10min / pxmm; TS.speedAfter10minMmS = TS.speedAfter10min / pxmm; end
        if ~isempty(TG)
            TG.meanDistMm = TG.meanDistPx / pxmm; TG.nearestNeighbourMm = TG.nearestNeighbourPx / pxmm;
            TG.meanDistAllRestingMm = TG.meanDistAllRestingPx / pxmm; TG.meanDistAllMovingMm = TG.meanDistAllMovingPx / pxmm;
        end
    end
    A.tracks = TT;
    A.perAnimal = TA; A.switches = TS; A.group = TG; A.synchrony = TY; A.quality = TQ; A.sizes = TZ;
    A.pxPerMm = pxmm; A.identityBy = ternary(useNames, 'names', 'position');
    A.bouts = mkTable(rowsBout, 'VariableNames', {'animal', 'phase', 'durationS'});
    A.switchCurves = SW; A.blocks = B; A.options = opt;
    % per-sample data for follow-up analyses (sleapWall)
    A.blocks(1).spd = S(1).spd; A.blocks(1).rest = S(1).rest; A.blocks(1).ph = S(1).ph;
    A.switchTimes = sw; A.phaseT = phT; A.phaseV = phV;
    A.restSpeedPx = opt.RestSpeed; A.firstVideo = vids{B(1).videos(1)};
    A.videos = vids; A.videoStart = tOff; A.videoFps = fps; A.videoFrames = nF;
    try
        writetable(TA, opt.OutFile, 'Sheet', 'per animal');
        writetable(A.bouts, opt.OutFile, 'Sheet', 'bouts');
        if ~isempty(TS), writetable(TS, opt.OutFile, 'Sheet', 'switches'); end
        if ~isempty(TG), writetable(TG, opt.OutFile, 'Sheet', 'group'); end
        if ~isempty(TY), writetable(TY, opt.OutFile, 'Sheet', 'rest synchrony'); end
        writetable(TQ, opt.OutFile, 'Sheet', 'quality');
        if ~isempty(TZ), writetable(TZ, opt.OutFile, 'Sheet', 'sizes'); end
        if exist('TF', 'var') && ~isempty(TF), writetable(TF, opt.OutFile, 'Sheet', 'swaps fixed'); end
        writetable(TT, opt.OutFile, 'Sheet', 'tracks');
        fprintf('\nSaved %s\n', opt.OutFile);
    catch err
        fprintf('\nCould not write %s (%s)\n', opt.OutFile, err.message);
    end
    A.steps = stepsAll;
    if opt.Plot
        plotAll(A, S, sw, boutsAll, opt, uf, un);
        plotVelocity(A, S, phT, phV, opt, uf, un);
        plotSnippets(A, S, sw, vids, tOff, fps, nF, opt, uf, un);
    end
end


% =========================================================================
% reading
% =========================================================================
function [cx, cy, names, sz, Nd] = readBody(file, bodyNodes, sizeNodes)
    tr = h5read(file, '/tracks');                 % frames x nodes x 2 x tracks
    if ndims(tr) < 4, tr = reshape(tr, size(tr, 1), size(tr, 2), size(tr, 3), 1); end
    nodes = lower(strtrim(readStrings(file, '/node_names')));
    sel = find(ismember(nodes, lower(bodyNodes)));
    if isempty(sel), sel = 1:numel(nodes); end
    cx = meanNan(tr(:, sel, 1, :), 2); cy = meanNan(tr(:, sel, 2, :), 2);
    % individual body points for posture (sleapStates): tectum, gut, left eye, right eye
    Nd = nan(size(tr, 1), 8, size(tr, 4));
    want = {'tectum', 'gut', 'left eye', 'right eye'};
    for w = 1:4
        c = find(strcmp(nodes, want{w}), 1);
        if ~isempty(c)
            Nd(:, 2 * w - 1, :) = reshape(tr(:, c, 1, :), size(tr, 1), 1, []);
            Nd(:, 2 * w, :) = reshape(tr(:, c, 2, :), size(tr, 1), 1, []);
        end
    end
    cx = reshape(cx, size(tr, 1), []); cy = reshape(cy, size(tr, 1), []);
    nTr = size(cx, 2);
    names = {};
    try
        names = readStrings(file, '/track_names');
        names = strtrim(names(1:min(end, nTr)));
    catch
    end
    if numel(names) ~= nTr, names = {}; end
    % body size: median distance between the two size nodes
    sz = nan(1, nTr);
    a = find(strcmp(nodes, lower(sizeNodes{1})), 1); b = find(strcmp(nodes, lower(sizeNodes{2})), 1);
    if isempty(a) || isempty(b), return; end
    d = hypot(squeeze(tr(:, a, 1, :) - tr(:, b, 1, :)), squeeze(tr(:, a, 2, :) - tr(:, b, 2, :)));
    d = reshape(d, size(tr, 1), nTr);
    for k = 1:nTr
        v = d(isfinite(d(:, k)), k);
        if numel(v) >= 20, sz(k) = median(v); end
    end
end


function kept = readKept(file, fps)
    txt = fileread(file);
    tok = regexp(txt, 'Parsed_showinfo[^\n]*?pts_time:\s*([-\d.eE]+)', 'tokens');
    kept = round(cellfun(@(c) str2double(c{1}), tok) * fps) + 1;
    kept = kept(:);
end


function S = indexFiles(folder, suffix, keyFun)
    S = struct();
    f = findFiles(folder, suffix);
    for i = 1:numel(f)
        k = keyFun(f{i});
        if ~isfield(S, k)
            S.(k) = f{i};
        else
            fprintf(['  WARNING: %s and %s both belong to video %s; only the first is used.\n', ...
                     '           Check which video each was tracked on.\n'], S.(k), f{i}, k);
        end
    end
end


function k = h5Key(f)
% video of an h5 file: from its /video_path (the file's own name is not used:
% exported files are often numbered differently from the videos)
    try
        vp = readStrings(f, '/video_path');
        k = vidKey(regexprep(vp{1}, '_edit(\.\w+)$', '$1'));
    catch
        [~, nm] = fileparts(f);
        k = vidKey(regexprep(nm, '(\.predictions|\.analysis|_edit)+$', ''));
    end
end


function k = keptKey(f)
    [~, nm] = fileparts(f);
    k = vidKey(regexprep(nm, '_kept$', ''));
end


function key = vidKey(p)
    p = strrep(char(p), '\', '/');
    [~, nm] = fileparts(p);
    key = matlab.lang.makeValidName(lower(nm));
end


function s = readStrings(file, ds)
    s = h5read(file, ds);
    if isstring(s), s = cellstr(s); end
    if ischar(s), s = cellstr(s); end
    s = cellfun(@(x) deblank(char(x(:)')), s, 'UniformOutput', false);
    s = s(:)';
end


function out = findFiles(folder, suffix)
    out = {};
    Ld = dir(folder);
    for i = 1:numel(Ld)
        if any(strcmp(Ld(i).name, {'.', '..'})), continue; end
        pth = fullfile(folder, Ld(i).name);
        if Ld(i).isdir
            % set-aside folders are not searched (Remove, not_used, old, unused, excluded ...)
            if ~isempty(regexpi(Ld(i).name, '^(remove|removed|not_?used|unused|old|excluded?|archive)', 'once')), continue; end
            out = [out, findFiles(pth, suffix)]; %#ok<AGROW>
        elseif numel(Ld(i).name) >= numel(suffix) && strcmpi(Ld(i).name(end - numel(suffix) + 1:end), suffix)
            out{end + 1} = pth; %#ok<AGROW>
        end
    end
end


% =========================================================================
% tracks
% =========================================================================
function [P, idx] = edgePositions(Tk, map, which)
% Last (or first) valid position of every track within 5 s of the file end
% (start); idx = the animal numbers (via map).
    nTr = size(Tk.X, 2); P = nan(nTr, 2);
    if strcmp(which, 'last'), win = Tk.t >= Tk.t(end) - 5; order = 'last';
    else, win = Tk.t <= Tk.t(1) + 5; order = 'first'; end
    for tr = 1:nTr
        j = find(win & isfinite(Tk.X(:, tr)), 1, order);
        if ~isempty(j), P(tr, :) = [Tk.X(j, tr), Tk.Y(j, tr)]; end
    end
    idx = map(:)';
end


function [ia, ib] = greedyMatch(A, B, radius)
    ia = []; ib = [];
    if isempty(A) || isempty(B), return; end
    D = sqrt(bsxfun(@minus, A(:, 1), B(:, 1)') .^ 2 + bsxfun(@minus, A(:, 2), B(:, 2)') .^ 2);
    D(~isfinite(D)) = Inf;
    while true
        [mn, i] = min(D(:));
        if ~isfinite(mn) || mn > radius, break; end
        [r, c] = ind2sub(size(D), i);
        ia(end + 1) = r; ib(end + 1) = c; %#ok<AGROW>
        D(r, :) = Inf; D(:, c) = Inf;
    end
end


function [X, Y] = bridge(t, X, Y, maxGap, maxDist)
% (not across a gap whose two ends are further apart than maxDist)
% Linear interpolation over gaps up to maxGap seconds.
    for a = 1:size(X, 2)
        ok = find(isfinite(X(:, a)));
        if numel(ok) < 2, continue; end
        g = find(diff(ok) > 1);
        for q = g(:)'
            i0 = ok(q); i1 = ok(q + 1);
            if t(i1) - t(i0) <= maxGap && hypot(X(i1, a) - X(i0, a), Y(i1, a) - Y(i0, a)) <= maxDist
                w = (t(i0 + 1:i1 - 1) - t(i0)) / (t(i1) - t(i0));
                X(i0 + 1:i1 - 1, a) = X(i0, a) + w * (X(i1, a) - X(i0, a));
                Y(i0 + 1:i1 - 1, a) = Y(i0, a) + w * (Y(i1, a) - Y(i0, a));
            end
        end
    end
end


function spd = speed2s(t, X, Y)
% Displacement from t-1 s to t+1 s, divided by the time between them.
    n = numel(t); spd = nan(size(X));
    lo = zeros(n, 1); hi = lo;
    j = 1;
    for i = 1:n
        while t(i) - t(j) > 1, j = j + 1; end
        lo(i) = j;
    end
    j = n;
    for i = n:-1:1
        while t(j) - t(i) > 1, j = j - 1; end
        hi(i) = j;
    end
    span = t(hi) - t(lo);
    ok = span >= 1.5 & span <= 2.5;
    d = hypot(X(hi, :) - X(lo, :), Y(hi, :) - Y(lo, :));
    spd(ok, :) = d(ok, :) ./ span(ok);
end


function [bd, nb] = bouts(t, rest, valid, minBout)
% Durations (s) of rest runs within valid data; a run ends at a gap.
    bd = []; dtm = median(diff(t));
    r = rest & valid;
    edges = diff([false; r; false]);
    st = find(edges == 1); en = find(edges == -1) - 1;
    for q = 1:numel(st)
        seg = st(q):en(q);
        if any(diff(t(seg)) > 3 * dtm)                % split at time gaps
            br = [0; find(diff(t(seg)) > 3 * dtm); numel(seg)];
            for w = 1:numel(br) - 1
                s2 = seg(br(w) + 1:br(w + 1));
                d = t(s2(end)) - t(s2(1)) + dtm;
                if d >= minBout, bd(end + 1) = d; end %#ok<AGROW>
            end
        else
            d = t(seg(end)) - t(seg(1)) + dtm;
            if d >= minBout, bd(end + 1) = d; end %#ok<AGROW>
        end
    end
    nb = numel(bd);
end


function [md, nn] = groupDist(X, Y)
    n = size(X, 1); md = nan(n, 1); nn = md;
    for i = 1:n
        ok = isfinite(X(i, :)) & isfinite(Y(i, :));
        if sum(ok) < 2, continue; end
        x = X(i, ok); y = Y(i, ok);
        D = hypot(x - x', y - y');
        md(i) = mean(D(triu(true(numel(x)), 1)));
        D(logical(eye(numel(x)))) = Inf;
        nn(i) = mean(min(D, [], 2));
    end
end


% =========================================================================
% light / dark
% =========================================================================
function [phT, phV, thr, b] = phaseTimeline(vids, nF, fps, tOff)
% Median brightness of one frame per minute; light = above the two-cluster
% threshold (one phase only if the clusters differ by < 25%).
    phT = []; b = [];
    for k = 1:numel(vids)
        v = VideoReader(vids{k});
        step = max(1, round(60 * fps(k)));
        for i = 1:step:nF(k)
            try
                f = read(v, i);
            catch
                continue
            end
            f = double(f(:, :, 1));
            phT(end + 1, 1) = tOff(k) + (i - 1) / fps(k); b(end + 1, 1) = median(f(:)); %#ok<AGROW>
        end
    end
    s = sort(b); best = Inf; thr = median(s);
    for i = 1:numel(s) - 1
        a = s(1:i); c = s(i + 1:end);
        vv = sum((a - mean(a)) .^ 2) + sum((c - mean(c)) .^ 2);
        if vv < best, best = vv; thr = (s(i) + s(i + 1)) / 2; end
    end
    lo = median(b(b < thr)); hi = median(b(b >= thr));
    if isempty(lo) || isempty(hi) || hi < 1.25 * lo
        thr = ternary(median(b) >= 95, min(b) / 1.5, max(b) * 1.5);
    end
    phV = b >= thr;
end


function W = excludeWindows(ex, t0, t)
% Exclusion windows in seconds from the session start.
    W = zeros(0, 2);
    if isempty(ex), return; end
    if isnumeric(ex), W = ex * 3600; return; end
    if ischar(ex) || isstring(ex), ex = cellstr(ex); end
    ex = reshape(ex, [], 2);
    if isempty(t0) || (isnumeric(t0) && isnan(t0))
        error('sleapIndividuals:exclude', 'Clock times in ''Exclude'' need ''StartTime''; or give hours from the start.');
    end
    day0 = floor(t0); s0 = (t0 - day0) * 86400;                % session start, s after midnight
    for q = 1:size(ex, 1)
        a = clockSec(ex{q, 1}); b = clockSec(ex{q, 2});
        if b < a, b = b + 86400; end
        a = a - s0; b = b - s0;
        if a < 0, a = a + 86400; b = b + 86400; end              % window on the next day
        W(end + 1, :) = [a b]; %#ok<AGROW>
    end
end


function s = clockSec(str)
    v = sscanf(strrep(char(str), '.', ':'), '%d:%d:%d');
    v(end + 1:3) = 0;
    s = v(1) * 3600 + v(2) * 60 + v(3);
end


function [phV, merged] = mergeShortPhases(phT, phV, minS)
% Runs of one phase shorter than minS that lie inside the recording (not at
% its start or end) take the phase of their surroundings.
    merged = zeros(0, 3); phV = phV(:);
    changed = true;
    while changed
        changed = false;
        d = diff([NaN; phV; NaN]); st = find(d(1:end - 1) ~= 0); en = [st(2:end) - 1; numel(phV)];
        for r = 2:numel(st) - 1                                  % inner runs only
            dur = phT(en(r)) - phT(st(r));
            if dur < minS
                newp = phV(st(r) - 1);
                merged(end + 1, :) = [phT(st(r)), phT(en(r)), newp]; %#ok<AGROW>
                phV(st(r):en(r)) = newp; changed = true; break
            end
        end
    end
    phV = logical(phV);
end


function sw = switches(phT, phV)
% [time, new phase] of changes that last >= 10 min
    sw = zeros(0, 2);
    if numel(phV) < 3, return; end
    ch = find(diff(phV(:)) ~= 0);
    for q = ch'
        newp = phV(q + 1);
        after = phT > phT(q) & phT <= phT(q) + 600;
        if all(phV(after) == newp)
            sw(end + 1, :) = [(phT(q) + phT(q + 1)) / 2, newp]; %#ok<AGROW>
        end
    end
end


% =========================================================================
% plots
% =========================================================================
function plotAll(A, S, sw, boutsAll, opt, uf, un)
    figure('Color', 'w', 'Name', 'SLEAP individuals', 'Position', [60 60 1300 820]);
    % 1 rest % per animal in 5-min bins
    subplot(2, 3, [1 2 3]);
    b = S(1); binS = 300;
    e = floor(b.t(1) / binS) * binS:binS:ceil(b.t(end) / binS) * binS;
    nA = size(b.rest, 2); M = nan(nA, numel(e) - 1);
    idx = discretize_(b.t, e);
    for a = 1:nA
        v = isfinite(b.spd(:, a));
        for k = 1:numel(e) - 1
            m = idx == k & v;
            if sum(m) >= 20, M(a, k) = 100 * mean(b.rest(m, a)); end
        end
    end
    h = imagesc((e(1:end - 1) + binS / 2) / 3600, 1:nA, M); set(h, 'AlphaData', isfinite(M));
    set(gca, 'YDir', 'normal', 'YTick', 1:nA, 'YTickLabel', A.blocks(1).labels, 'TickLabelInterpreter', 'none', 'Color', [1 1 1]);
    colormap(gca, flipud(gray(64))); caxis([0 max(50, prctile_(M(:), 99))]); cb = colorbar; ylabel(cb, '% of time at rest');
    hold on
    for q = 1:size(sw, 1)
        plot(sw(q, 1) / 3600 * [1 1], [0.5 nA + 0.5], ternary(sw(q, 2) == 0, 'b-', 'r-'), 'LineWidth', 1.5);
    end
    xlabel('hours from session start (blue = lights-off, red = lights-on; white = not tracked)');
    title('Rest per animal (5-min bins)');
    % 2 bout durations
    subplot(2, 3, 4); hold on
    cols = {[0.1 0.3 0.8], [0.9 0.6 0.1]}; nm = {'dark', 'light'}; hh = []; lg = {};
    for phs = [1 2]
        bd = sort(boutsAll{phs});
        if isempty(bd), continue; end
        hh(end + 1) = stairs(bd, 1 - (0:numel(bd) - 1)' / numel(bd), 'Color', cols{phs}, 'LineWidth', 1.5); %#ok<AGROW>
        lg{end + 1} = nm{phs}; %#ok<AGROW>
    end
    set(gca, 'XScale', 'log', 'YScale', 'log'); xlabel('rest bout duration (s)'); ylabel('fraction of bouts longer');
    if ~isempty(hh), legend(hh, lg, 'Location', 'southwest'); end
    title(sprintf('Rest bouts (>= %g s)', opt.MinBoutS));
    % 3 speed distribution by phase, with the rest threshold
    subplot(2, 3, 5); hold on; hh = []; lg = {};
    ed = logspace(log10(0.02 * opt.RestSpeed), log10(200 * opt.RestSpeed), 60);
    for phs = [0 1]
        v = b.spd(repmat(b.ph == phs, 1, nA) & isfinite(b.spd));
        if isempty(v), continue; end
        c = histc_(v, ed);
        hh(end + 1) = plot(uf * sqrt(ed(1:end - 1) .* ed(2:end)), c / sum(c), 'Color', cols{phs + 1}, 'LineWidth', 1.5); %#ok<AGROW>
        lg{end + 1} = nm{phs + 1}; %#ok<AGROW>
    end
    yl = ylim; plot(uf * opt.RestSpeed * [1 1], yl, 'k--');
    set(gca, 'XScale', 'log'); xlabel(sprintf('speed over 2 s (%s/s)', un)); ylabel('fraction of samples');
    if ~isempty(hh), legend(hh, lg, 'Location', 'northeast'); end
    title('Speed distribution (dashed = rest threshold)');
    % 4 step lengths between SLEAP frames, with the jump limit
    subplot(2, 3, 6); hold on
    st = A.steps(A.steps > 0);
    if ~isempty(st)
        ed = logspace(log10(max(0.05, min(st))), log10(max(st)), 60);
        c = histc_(st, ed);
        plot(uf * sqrt(ed(1:end - 1) .* ed(2:end)), c / sum(c), 'k', 'LineWidth', 1.5);
        set(gca, 'XScale', 'log', 'YScale', 'log');
        yl = [min(c(c > 0)) / sum(c), max(c) / sum(c) * 2];
        plot(uf * opt.MaxJumpPx * [1 1], yl, 'r--', 'LineWidth', 1.5); ylim(yl);
    end
    xlabel(sprintf('step between SLEAP frames (%s)', un)); ylabel('fraction of steps');
    title('Steps (red = jump limit; beyond it positions are cut)');
    % switch responses in their own figure, if any
    if ~isempty(A.switchCurves)
        figure('Color', 'w', 'Name', 'Light switches'); hold on; hh = []; lg = {};
        for q = 1:numel(A.switchCurves)
            c = A.switchCurves(q);
            hh(end + 1) = plot(c.binCentreMin, uf * mean(c.speed, 1, 'omitnan'), 'LineWidth', 1.5); %#ok<AGROW>
            lg{end + 1} = sprintf('%s (n = %d)', c.type, size(c.speed, 1)); %#ok<AGROW>
        end
        yl = ylim; plot([0 0], yl, 'k:');
        xlabel('minutes from switch'); ylabel(sprintf('speed (%s/s), mean of animals', un));
        legend(hh, lg, 'Location', 'best'); title('Responses to the light switches');
    end
end


function k = discretize_(x, e)
    k = zeros(size(x));
    for i = 1:numel(e) - 1, k(x >= e(i) & x < e(i + 1)) = i; end
end


function c = histc_(v, ed)
    c = zeros(1, numel(ed) - 1);
    for i = 1:numel(ed) - 1, c(i) = sum(v >= ed(i) & v < ed(i + 1)); end
end


function xline_(x, style)
    yl = ylim; plot([x x], yl, style);
end


% =========================================================================
% small helpers
% =========================================================================
function T = mkTable(rows, ~, names)
% cell2table that also works for no rows (call: mkTable(rows, 'VariableNames', names))
    if isempty(rows), rows = cell(0, numel(names)); end
    T = cell2table(rows, 'VariableNames', names);
end


function s = clockStr(t, t0)
    if isnan(t0), s = sprintf('%.2f h', t / 3600);
    else, s = datestr(t0 + t / 86400, 'dd mmm HH:MM'); end
end


function s = vrange(L, ks)
    if numel(ks) == 1, s = L(ks).name;
    else, s = sprintf('%s ... %s', L(ks(1)).name, L(ks(end)).name); end
end


function p = signTest(d)
    d = d(isfinite(d) & d ~= 0); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0));
    p = min(1, 2 * sum(arrayfun(@(i) nchoosek(n, i), 0:k)) / 2 ^ n);
end


function m = meanNan(x, dim)
    n = sum(~isnan(x), dim); x(isnan(x)) = 0;
    m = sum(x, dim) ./ n; m(n == 0) = NaN;
end


function v = medianOr(x), if isempty(x), v = NaN; else, v = median(x); end, end
function v = meanOr(x), if isempty(x), v = NaN; else, v = mean(x); end, end
function v = maxOr(x), if isempty(x), v = NaN; else, v = max(x); end, end


function v = prctile_(x, p)
    x = sort(x(isfinite(x))); if isempty(x), v = NaN; return; end
    v = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


% =========================================================================
% identities and sizes
% =========================================================================
function [ok, why, isDefault] = namesUsable(Tu)
% every file has names, none repeated within a file, not SLEAP defaults
    ok = false; why = ''; isDefault = false;
    noNames = cellfun(@(c) isempty(c.names), Tu);
    if any(noNames)
        why = sprintf('%d of %d files have no track names', sum(noNames), numel(Tu)); return
    end
    rep = cellfun(@(c) numel(unique(c.names)) < numel(c.names), Tu);
    if any(rep)
        why = sprintf('names repeated within %d files', sum(rep)); return
    end
    nm = cellfun(@(c) c.names, Tu, 'UniformOutput', false);
    alln = unique([nm{:}]);
    isDefault = all(~cellfun(@isempty, regexp(alln, '^track_?\d+$', 'once')));
    if isDefault
        why = sprintf(['only SLEAP''s default names (%s). If your student kept each animal on the same ', ...
                       'track number in every file, run again with ''LinkBy'', ''names''; see the TRACKS table'], ...
                      strjoin(alln(1:min(end, 8)), ', '));
        return
    end
    ok = true;
end


function TT = trackTable(T, used, L, minFrac)
% Per file: number of track slots, the tracks kept and their share of frames.
    fprintf('\nTRACKS per file (share of frames; tracks below %.0f%% are ignored)\n', 100 * minFrac);
    rows = {};
    for k = used
        nm = T{k}.allNames;
        if isempty(nm), nm = arrayfun(@(i) sprintf('#%d', i), 1:T{k}.nSlots, 'UniformOutput', false); end
        fr = T{k}.allFrac; [~, o] = sort(fr, 'descend');
        kept = o(fr(o) >= minFrac); dropped = sum(fr < minFrac & fr > 0); empty = sum(fr == 0);
        txt = strjoin(arrayfun(@(i) sprintf('%s %.0f%%', nm{i}, 100 * fr(i)), kept, 'UniformOutput', false), ', ');
        fprintf('  %-40s %2d slots, %d used: %s', L(k).name, T{k}.nSlots, numel(kept), txt);
        if dropped, fprintf(' (+%d fragments ignored)', dropped); end
        if empty, fprintf(' (+%d empty)', empty); end
        fprintf('\n');
        for i = 1:numel(fr)
            rows(end + 1, :) = {L(k).name, nm{i}, 100 * fr(i), fr(i) >= minFrac}; %#ok<AGROW>
        end
    end
    TT = cell2table(rows, 'VariableNames', {'video', 'track', 'percentFrames', 'used'});
end


function t0 = parseStart(v)
    t0 = v;
    if isnumeric(v), return; end
    if isa(v, 'datetime'), t0 = datenum(v); return; end
    v = char(v);
    if isempty(regexp(v, '\d{4}|\d{1,2}[-./]\w{2,3}[-./]\d{2,4}', 'once'))
        error('sleapIndividuals:start', ['StartTime ''%s'' has no date. Give the date and time the FIRST video ', ...
              'started, e.g. ''2019-07-23 11:09''.'], v);
    end
    fmts = {'yyyy-mm-dd HH:MM:SS', 'yyyy-mm-dd HH:MM', 'dd.mm.yyyy HH:MM:SS', 'dd.mm.yyyy HH:MM', ...
            'yyyymmdd_HH-MM', 'dd-mmm-yyyy HH:MM:SS', 'dd-mmm-yyyy HH:MM'};
    for f = 1:numel(fmts)
        try
            t0 = datenum(v, fmts{f});
            if strcmp(datestr(t0, fmts{f}), v), return; end
        catch
        end
    end
    t0 = datenum(v);
end


function [gmap, refSize, note] = joinBySize(bs, tol, enabled, L, blocks)
% Give the animals of each position-linked segment global numbers. Later
% segments are joined to earlier animals only if every animal's size
% matches exactly one earlier animal (see uniqueAssign).
    note = '';
    refSize = bs{1}; gmap = {1:numel(bs{1})};
    for b = 2:numel(bs)
        s = bs{b}; g = zeros(1, numel(s));
        if enabled && all(isfinite(s)) && all(isfinite(refSize))
            D = abs(log(s(:) ./ refSize(:)'));                 % segment animals x known animals
            [g, ok] = uniqueAssign(D, log(1 + tol));
            if ok
                note = sprintf('%s  segment %d (%s) joined to earlier animals by size\n', note, b, vrange(L, blocks{b}.videos));
            else
                g(:) = 0;
                note = sprintf(['%s  segment %d (%s): sizes do not identify the animals unambiguously, ', ...
                                'counted as new animals\n'], note, b, vrange(L, blocks{b}.videos));
            end
        elseif b > 1
            note = sprintf('%s  segment %d (%s): new animal numbers (no size join)\n', note, b, vrange(L, blocks{b}.videos));
        end
        for i = find(g == 0), refSize(end + 1) = s(i); g(i) = numel(refSize); end %#ok<AGROW>
        gmap{b} = g;
    end
end


function [g, ok] = uniqueAssign(D, thr)
% Best one-to-one assignment (brute force for <= 8 animals, else greedy);
% ok only if every pair is within thr and each animal's next candidate is
% clearly worse (>= 3x the size difference of its match, and >= 5%).
    [n, m] = size(D); g = zeros(1, n); ok = false;
    if n > m, return; end
    if m <= 8
        P = perms(1:m); P = unique(P(:, 1:n), 'rows');
        cost = zeros(size(P, 1), 1);
        for r = 1:size(P, 1), cost(r) = sum(D(sub2ind(size(D), 1:n, P(r, :)))); end
        [~, r] = min(cost); g = P(r, :);
    else
        Dw = D;
        for q = 1:n
            [~, ii] = min(Dw(:)); [i, j] = ind2sub(size(Dw), ii); g(i) = j; Dw(i, :) = Inf; Dw(:, j) = Inf;
        end
    end
    best = D(sub2ind(size(D), 1:n, g));
    D2 = D; D2(sub2ind(size(D), 1:n, g)) = Inf;
    second = min(D2, [], 2)';
    ok = all(best <= thr) && all(second >= max(3 * best, log(1.05)));
end


function [TZ, note] = sizeTable(T, used, L, labels, tol, pxmm, useNames)
% Size of every animal in every file; with names, flag files in which two
% names fit the sizes better swapped.
    nA = numel(labels); Z = nan(numel(used), nA);
    for q = 1:numel(used)
        k = used(q);
        for tr = 1:numel(T{k}.gid)
            if T{k}.gid(tr) > 0, Z(q, T{k}.gid(tr)) = T{k}.size(tr); end
        end
    end
    note = '';
    if all(isnan(Z(:))), TZ = table(); note = sprintf('No size nodes found; no size check.\n'); return; end
    med = nan(1, nA);
    for a = 1:nA, v = Z(isfinite(Z(:, a)), a); if ~isempty(v), med(a) = median(v); end, end
    rows = {};
    for q = 1:numel(used)
        for a = 1:nA
            if isfinite(Z(q, a))
                rows(end + 1, :) = {L(used(q)).name, labels{a}, Z(q, a), Z(q, a) / pxmm, 100 * (Z(q, a) / med(a) - 1)}; %#ok<AGROW>
            end
        end
    end
    TZ = cell2table(rows, 'VariableNames', {'video', 'animal', 'sizePx', 'sizeMm', 'percentFromOwnMedian'});
    [ms, ord] = sort(med);
    sep = exp(diff(log(ms))) - 1;                            % relative gap between neighbours in size
    unit = ternary(isnan(pxmm), 'px', 'mm'); f = ternary(isnan(pxmm), 1, 1 / max(pxmm, eps));
    note = sprintf('\nBODY SIZE (tectum-gut, %s; median over files, spread across files)\n', unit);
    for a = ord
        v = Z(:, a); v = v(isfinite(v));
        note = sprintf('%s  %-12s %6.2f  (range %.2f-%.2f, %d files)\n', note, labels{a}, f * med(a), ...
                       f * min(v), f * max(v), numel(v));
    end
    if numel(sep) >= 1
        [mn, i] = min(sep);
        note = sprintf(['%s  Closest pair in size: %s and %s (%.0f%% apart). Sizes can tell animals apart ', ...
                        'where neighbours differ by more than the spread within an animal.\n'], note, ...
                       labels{ord(i)}, labels{ord(i + 1)}, 100 * mn);
    end
    if useNames
        lt = log(1 + tol); nflag = 0;
        for q = 1:numel(used)
            z = Z(q, :);
            for i = 1:nA - 1
                for j = i + 1:nA
                    if ~isfinite(z(i)) || ~isfinite(z(j)), continue; end
                    own = abs(log(z(i) / med(i))) + abs(log(z(j) / med(j)));
                    swp = abs(log(z(i) / med(j))) + abs(log(z(j) / med(i)));
                    if own > 2 * lt && swp < own / 2
                        nflag = nflag + 1;
                        note = sprintf('%s  CHECK %s: %s and %s fit better swapped (sizes %.2f / %.2f vs usual %.2f / %.2f)\n', ...
                                       note, L(used(q)).name, labels{i}, labels{j}, f * z(i), f * z(j), f * med(i), f * med(j));
                    end
                end
            end
        end
        if nflag == 0, note = sprintf('%s  No file in which two names fit better swapped.\n', note); end
    end
end


function pxmm = readScale(v)
    pxmm = NaN;
    if isempty(v), return; end
    if isnumeric(v), pxmm = v; return; end
    c = load(v);
    if isfield(c, 'cal'), pxmm = c.cal.pxPerMm; elseif isfield(c, 'pxPerMm'), pxmm = c.pxPerMm; end
end


function c = natSort(c)
% natural order: tadpole2 before tadpole10
    key = c;
    for i = 1:numel(c)
        [num, txt] = regexp(c{i}, '\d+', 'match', 'split');
        k = txt{1};
        for j = 1:numel(num), k = [k sprintf('%010d', str2double(num{j})) txt{j + 1}]; end %#ok<AGROW>
        key{i} = lower(k);
    end
    [~, i] = sort(key); c = c(i);
end


function [thr, note] = speedDip(spd, uf, un)
% Two-state fit (Gaussian mixture on log10 speed, EM); threshold = speed
% between the two means where both states are equally likely.
    v = log10(spd(isfinite(spd) & spd > 0)); v = v(:);
    thr = 2; note = '';
    if numel(v) < 1000
        note = sprintf('Too few speeds for ''dip''; rest threshold left at 2 px/s\n'); return
    end
    if numel(v) > 300000, v = v(round(linspace(1, numel(v), 300000))); end
    mu = [prctile_(v, 25), prctile_(v, 75)]; sd = [1 1] * std(v) / 2; w = [0.5 0.5];
    for it = 1:300
        p1 = w(1) * normpdf_(v, mu(1), sd(1)); p2 = w(2) * normpdf_(v, mu(2), sd(2));
        r = p1 ./ max(p1 + p2, realmin);
        n1 = sum(r); n2 = numel(v) - n1;
        muN = [sum(r .* v) / n1, sum((1 - r) .* v) / n2];
        sd = [sqrt(sum(r .* (v - muN(1)) .^ 2) / n1), sqrt(sum((1 - r) .* (v - muN(2)) .^ 2) / n2)];
        sd = max(sd, 0.02); w = [n1 n2] / numel(v);
        if max(abs(muN - mu)) < 1e-6, mu = muN; break; end
        mu = muN;
    end
    if mu(1) > mu(2), mu = fliplr(mu); sd = fliplr(sd); w = fliplr(w); end
    if mu(2) - mu(1) < 0.3
        note = sprintf('Speed states not separated (means < 2x apart); rest threshold left at 2 px/s\n'); return
    end
    x = linspace(mu(1), mu(2), 2000);
    [~, j] = min(abs(w(1) * normpdf_(x, mu(1), sd(1)) - w(2) * normpdf_(x, mu(2), sd(2))));
    thr = 10 ^ x(j);
    note = sprintf(['Speed states (fit to log speed): slow %.2f %s/s (%.0f%% of samples), fast %.2f %s/s (%.0f%%); ', ...
                    'equally likely at %.2f %s/s -> rest threshold\n'], uf * 10 ^ mu(1), un, 100 * w(1), ...
                   uf * 10 ^ mu(2), un, 100 * w(2), uf * thr, un);
end


function y = normpdf_(x, m, s)
    y = exp(-0.5 * ((x - m) / s) .^ 2) / (s * sqrt(2 * pi));
end


function [T, TF, note] = fixSwaps(T, used, L, labels, tol, uf, un)
% Per file: while two names fit the sizes clearly better swapped (same rule
% as the CHECK lines), swap the pair that improves most. The animals' usual
% sizes are the medians over all files before fixing. As a separate check,
% the distance between an animal's last position in the previous file and
% its first position in this one (and from this file to the next) is
% reported for the old and the new assignment.
    nA = numel(labels); lt = log(1 + tol);
    Z = nan(numel(used), nA);
    for q = 1:numel(used)
        k = used(q);
        for tr = 1:numel(T{k}.gid), Z(q, T{k}.gid(tr)) = T{k}.size(tr); end
    end
    med = nan(1, nA);
    for a = 1:nA, v = Z(isfinite(Z(:, a)), a); if ~isempty(v), med(a) = median(v); end, end
    rows = {}; note = '';
    for q = 1:numel(used)
        k = used(q); g0 = T{k}.gid; g = g0;
        for it = 1:nA
            z = nan(1, nA); z(g) = T{k}.size;
            best = 0; bi = 0; bj = 0;
            for i = 1:nA - 1
                for j = i + 1:nA
                    if ~isfinite(z(i)) || ~isfinite(z(j)) || ~isfinite(med(i)) || ~isfinite(med(j)), continue; end
                    own = abs(log(z(i) / med(i))) + abs(log(z(j) / med(j)));
                    swp = abs(log(z(i) / med(j))) + abs(log(z(j) / med(i)));
                    if own > 2 * lt && swp < own / 2 && own - swp > best, best = own - swp; bi = i; bj = j; end
                end
            end
            if bi == 0, break; end
            ti = find(g == bi); tj = find(g == bj); g(ti) = bj; g(tj) = bi;
        end
        if isequal(g, g0), continue; end
        % positions must agree: the moved animals must sit clearly closer to
        % their new names at the file boundaries (< half the distance)
        [dOld, dNew] = boundaryCheck(T, used, q, g0, g);
        moved = find(g ~= g0);
        desc = strjoin(arrayfun(@(tr) sprintf('%s -> %s', labels{g0(tr)}, labels{g(tr)}), moved, ...
                                'UniformOutput', false), ', ');
        okPos = isfinite(dOld) && isfinite(dNew) && dNew < 0.5 * dOld;
        if okPos
            T{k}.gid = g; verdict = 'SWAPPED';
        elseif isfinite(dOld) && isfinite(dNew) && dNew >= dOld
            verdict = 'kept (positions fit the original names)';
        else
            verdict = 'kept (positions inconclusive) - CHECK this file';
        end
        note = sprintf('%s  %s: sizes suggest %s; boundary distance %s -> %s %s => %s\n', note, L(k).name, desc, ...
                       numStr(uf * dOld), numStr(uf * dNew), un, verdict);
        for tr = moved
            rows(end + 1, :) = {L(k).name, labels{g0(tr)}, labels{g(tr)}, uf * T{k}.size(tr), uf * med(g(tr)), ...
                                uf * dOld, uf * dNew, okPos}; %#ok<AGROW>
        end
    end
    if isempty(rows)
        TF = table(); note = sprintf('No file in which the sizes suggest swapped names.\n');
    else
        TF = cell2table(rows, 'VariableNames', {'video', 'nameInFile', 'suggestedName', 'size', 'usualSizeOfSuggested', ...
                                               'boundaryDistOriginal', 'boundaryDistSwapped', 'swapped'});
        note = sprintf(['Size check of the names (swapped only if the animals'' positions at the file boundaries ', ...
                        'agree, i.e. distance at least halved):\n%s'], note);
    end
end


function [dOld, dNew] = boundaryCheck(T, used, q, g0, g)
% Mean distance, over the moved animals, between their positions at the
% boundaries with the previous and next file (only if they adjoin, < 5 s).
    k = used(q); moved = find(g ~= g0); dO = []; dN = [];
    nb = [];
    if q > 1 && T{k}.t(1) - T{used(q - 1)}.t(end) < 5, nb(end + 1, :) = [used(q - 1), 1]; end
    if q < numel(used) && T{used(q + 1)}.t(1) - T{k}.t(end) < 5, nb(end + 1, :) = [used(q + 1), 0]; end
    for r = 1:size(nb, 1)
        o = T{nb(r, 1)}; isPrev = nb(r, 2) == 1;
        for tr = moved
            pk = edgePt(T{k}, tr, ternary(isPrev, 'first', 'last'));
            for which = 1:2
                gid = ternary(which == 1, g0(tr), g(tr));
                to = find(o.gid == gid, 1);
                if isempty(to), continue; end
                po = edgePt(o, to, ternary(isPrev, 'last', 'first'));
                d = hypot(pk(1) - po(1), pk(2) - po(2));
                if which == 1, dO(end + 1) = d; else, dN(end + 1) = d; end %#ok<AGROW>
            end
        end
    end
    dOld = mean(dO(isfinite(dO))); dNew = mean(dN(isfinite(dN)));
    if isempty(dO) || all(~isfinite(dO)), dOld = NaN; end
    if isempty(dN) || all(~isfinite(dN)), dNew = NaN; end
end


function p = edgePt(Tk, tr, which)
    j = find(isfinite(Tk.X(:, tr)), 1, which);
    if isempty(j), p = [NaN NaN]; else, p = [Tk.X(j, tr), Tk.Y(j, tr)]; end
end


function s = numStr(x)
    if isnan(x), s = 'n/a'; else, s = sprintf('%.1f', x); end
end



% =========================================================================
% speed over time and raw track snippets
% =========================================================================
function plotVelocity(A, S, phT, phV, opt, uf, un)
    b = S(1); lab = A.blocks(1).labels; nA = size(b.spd, 2);
    binS = 300;
    e = floor(b.t(1) / binS) * binS:binS:ceil(b.t(end) / binS) * binS;
    idx = zeros(size(b.t));
    for k = 1:numel(e) - 1, idx(b.t >= e(k) & b.t < e(k + 1)) = k; end
    V = nan(numel(e) - 1, nA);
    for a = 1:nA
        v = isfinite(b.spd(:, a));
        for k = 1:numel(e) - 1
            m = idx == k & v;
            if sum(m) >= 20, V(k, a) = uf * mean(b.spd(m, a)); end
        end
    end
    x = (e(1:end - 1) + binS / 2) / 3600;
    figure('Color', 'w', 'Name', 'Speed over time', 'Position', [80 80 1200 450]); hold on
    yMax = max(1, 1.1 * max(V(:)));
    % shade the dark periods (from the image brightness)
    dk = ~phV(:)'; d = diff([0 dk 0]); st = find(d == 1); en = find(d == -1) - 1;
    for q = 1:numel(st)
        x0 = phT(st(q)) / 3600; x1 = phT(min(en(q) + 1, numel(phT))) / 3600;
        patch([x0 x1 x1 x0], [0 0 yMax yMax], [0.85 0.85 0.92], 'EdgeColor', 'none');
    end
    col = lines(nA); hh = zeros(1, nA);
    for a = 1:nA, hh(a) = plot(x, V(:, a), '-', 'Color', [col(a, :) 0.6], 'LineWidth', 0.8); end
    hm = plot(x, meanNan(V, 2), 'k-', 'LineWidth', 2.5);
    ylim([0 yMax]); xlim([x(1) - 0.1, x(end) + 0.1]);
    xlabel('hours from session start (shaded = dark; gaps = not tracked)');
    ylabel(sprintf('mean speed (%s/s), 5-min bins', un));
    legend([hh hm], [lab, {'mean of animals'}], 'Interpreter', 'none', 'Location', 'eastoutside');
    title('Swimming speed over time');
    box on
end


function plotSnippets(A, S, sw, vids, tOff, fps, nF, opt, uf, un)
    b = S(1); lab = A.blocks(1).labels; nA = size(b.X, 2); W = opt.SnippetS;
    dtm = median(diff(b.t)); col = lines(nA);
    phName = {'dark', 'light'};
    starts = nan(1, 2);
    if ~isempty(opt.SnippetStart)
        starts([2 1]) = opt.SnippetStart(:)' * 3600;           % given as [light dark]
    end
    figure('Color', 'w', 'Name', 'Raw tracks', 'Position', [100 60 1150 850]);
    for c = 1:2                                                % 1 = light, 2 = dark (left to right)
        phs = 2 - c;                                           % light = 1, dark = 0
        t0 = starts(phs + 1);
        if isnan(t0), t0 = pickSnippet(b, phs, W, dtm, sw); end
        subplot(2, 2, c);
        if isnan(t0)
            axis off; title(sprintf('%s: no %g-s stretch with all animals tracked', phName{phs + 1}, W)); continue
        end
        m = b.t >= t0 & b.t < t0 + W;
        % video frame at the snippet start as background
        k = find(t0 >= tOff, 1, 'last');
        img = [];
        try
            fr = min(nF(k), max(1, round((t0 - tOff(k)) * fps(k)) + 1));
            img = readFrameSafe(vids{k}, fr);
        catch
        end
        if ~isempty(img)
            if size(img, 3) == 3, img = img(:, :, 1); end
            imshow(img, []); hold on
        else
            hold on; set(gca, 'YDir', 'reverse'); axis equal
        end
        for a = 1:nA
            plot(b.X(m, a), b.Y(m, a), '-', 'Color', col(a, :), 'LineWidth', 1.2);
            j = find(m & isfinite(b.X(:, a)), 1, 'last');
            if ~isempty(j), plot(b.X(j, a), b.Y(j, a), 'o', 'MarkerFaceColor', col(a, :), 'MarkerEdgeColor', 'w', 'MarkerSize', 6); end
        end
        % zoom to the animals with a margin, plus a scale bar
        xs = b.X(m, :); ys = b.Y(m, :); xs = xs(isfinite(xs)); ys = ys(isfinite(ys));
        if ~isempty(xs)
            pad = 40; xlim([min(xs) - pad, max(xs) + pad]); ylim([min(ys) - pad, max(ys) + pad]);
        end
        if uf ~= 1
            L10 = 10 / uf; xl = xlim; yl = ylim;
            plot(xl(1) + 15 + [0 L10], (yl(2) - 15) * [1 1], 'w-', 'LineWidth', 3);
            text(xl(1) + 15, yl(2) - 30, '10 mm', 'Color', 'w', 'FontWeight', 'bold');
        end
        title(sprintf('%s: tracks over %g s from %.2f h (dot = end)', phName{phs + 1}, W, t0 / 3600));
        % speed traces for the same window
        subplot(2, 2, c + 2); hold on
        tt = b.t(m) - t0;
        for a = 1:nA, plot(tt, uf * b.spd(m, a), '-', 'Color', col(a, :), 'LineWidth', 1); end
        plot([0 W], uf * opt.RestSpeed * [1 1], 'k--');
        xlim([0 W]); xlabel('s'); ylabel(sprintf('speed over 2 s (%s/s)', un));
        title('speed (dashed = rest threshold)');
        if c == 1, legend(lab, 'Interpreter', 'none', 'Location', 'northeast'); end
        box on
    end
end


function t0 = pickSnippet(b, phs, W, dtm, sw)
% A window of W s inside one phase, >= 10 min from any switch, with all
% animals tracked in >= 90% of its samples; the candidate in the middle of
% that phase's tracked time is taken.
    t0 = NaN; cand = [];
    for s0 = b.t(1):W:b.t(end) - W
        m = b.t >= s0 & b.t < s0 + W;
        if sum(m) < 0.8 * W / dtm, continue; end
        if any(b.ph(m) ~= phs), continue; end
        if ~isempty(sw) && any(abs(sw(:, 1) - (s0 + W / 2)) < 600), continue; end
        if mean(all(isfinite(b.X(m, :)), 2)) < 0.9, continue; end
        cand(end + 1) = s0; %#ok<AGROW>
    end
    if ~isempty(cand), t0 = cand(ceil(numel(cand) / 2)); end
end


function [nd, nr, tt] = groupRestCount(t, X, Y, lag, speed)
% identity-free rest per frame (frames with a frame ~lag s before and after)
    maxD = speed * lag; nF = numel(t);
    nd = zeros(nF, 1); nr = zeros(nF, 1); okF = false(nF, 1);
    tol = 0.3 * lag; t = t(:);
    I1 = interp1(t, (1:nF)', t - lag, 'nearest'); I2 = interp1(t, (1:nF)', t + lag, 'nearest');
    for f = 1:nF
        i1 = I1(f); i2 = I2(f);
        if isnan(i1) || isnan(i2) || abs(t(i1) - (t(f) - lag)) > tol || abs(t(i2) - (t(f) + lag)) > tol, continue; end
        a = isfinite(X(f, :)); b = isfinite(X(i1, :)); c = isfinite(X(i2, :));
        if ~any(a) || sum(b) < sum(a) || sum(c) < sum(a), continue; end   % a missed animal would look like movement
        x = X(f, a)'; y = Y(f, a)';
        db = min(hypot(x - X(i1, b), y - Y(i1, b)), [], 2);
        dc = min(hypot(x - X(i2, c), y - Y(i2, c)), [], 2);
        nd(f) = numel(x); nr(f) = sum(db <= maxD & dc <= maxD); okF(f) = true;
    end
    nd = nd(okF); nr = nr(okF); tt = t(okF);
end
