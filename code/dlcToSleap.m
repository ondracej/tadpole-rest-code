function out = dlcToSleap(src, outFolder, varargin)
%DLCTOSLEAP  Convert multi-animal DeepLabCut .csv results into SLEAP-style
%analysis .h5 files, so sleapIndividuals, sleapWall and sleapPool (and the
%SLEAP check in runSessions) can use them unchanged.
%
%   dlcToSleap('G:\...\DLC folder', 'G:\...\DLC_h5')
%
%   For every video, ONE result file is used: the one matching 'Model',
%   'Tracker' and 'Filtered' (default: model containing 'best-110', skeleton
%   tracker '_sk', filtered) - the most complete set in the inventory.
%   Output: <video>.analysis.h5 with /tracks (frames x nodes x 2 x animals),
%   /node_names (renamed to the SLEAP project's: L-Eye -> left eye, R-Eye ->
%   right eye, Tectum -> tectum, Gut -> gut), /track_names and /video_path (<video>.avi, used to match
%   the file to its video). Track names are written as track_0..track_4:
%   DeepLabCut's T1..T5 are NOT the same animal from one video to the next,
%   so sleapIndividuals links animals across videos by position (and body
%   size), as for SLEAP's default names.
%
%   Options
%     'Model'          text the model name must contain (default 'best-110')
%     'Tracker'        'sk', 'el', 'bx' or '' (default 'sk')
%     'Filtered'       true (default) / false
%     'MinLikelihood'  points below this are set missing (default 0.5)
%     'Strip'          regexp removed from the video name (default '_converted$')
%     'Videos'         folder(s) of the videos: frame counts are compared
%     'Relink'         true (default): ignore DeepLabCut's animal labels (they
%                      swap often) and re-assign the animals frame by frame:
%                      each animal takes the detection nearest to its last
%                      position (best overall assignment). Body points farther
%                      than 2x the typical tectum-gut distance from their
%                      tectum are dropped (points of another animal).
%     'Rename'         n x 2 cell {old, new}: corrects video names of the DLC
%                      files, e.g. {'20190720_21-30', '20190720_09-30'}
    p = inputParser;
    p.addParameter('Model', 'best-110');
    p.addParameter('Tracker', 'sk');
    p.addParameter('Filtered', true);
    p.addParameter('MinLikelihood', 0.5);
    p.addParameter('Strip', '_converted$');
    p.addParameter('Videos', {});
    p.addParameter('Rename', {});
    p.addParameter('Relink', true);
    p.parse(varargin{:}); opt = p.Results;
    if ~exist(outFolder, 'dir'), mkdir(outFolder); end

    L = dir(fullfile(src, '**', '*.csv'));
    L = L(~cellfun(@isempty, regexp({L.name}, 'DLC_', 'once')));
    sel = false(1, numel(L)); vid = cell(1, numel(L));
    for k = 1:numel(L)
        tok = regexp(L(k).name, '^(.*?)DLC_(.*?)(_(el|sk|bx))?(_filtered)?\.csv$', 'tokens', 'once');
        if isempty(tok), continue; end
        vid{k} = regexprep(tok{1}, opt.Strip, '');
        for r = 1:size(opt.Rename, 1), vid{k} = strrep(vid{k}, opt.Rename{r, 1}, opt.Rename{r, 2}); end
        trk = regexprep(tok{3}, '^_', ''); isF = ~isempty(tok{end});
        sel(k) = ~isempty(strfind(tok{2}, opt.Model)) && strcmp(trk, opt.Tracker) && isF == logical(opt.Filtered);
    end
    L = L(sel); vid = vid(sel);
    [vid, o] = unique(vid); L = L(o);
    if isempty(L), error('dlcToSleap:none', 'No files match model "%s", tracker "%s", filtered %d.', opt.Model, opt.Tracker, opt.Filtered); end
    fprintf('%d videos (model *%s*, tracker %s, filtered %d)\n', numel(L), opt.Model, opt.Tracker, opt.Filtered);

    vf = struct();                                     % frame counts of the real videos, if given
    if ~isempty(opt.Videos)
        V = opt.Videos; if ~iscell(V), V = {V}; end
        for q = 1:numel(V)
            A = aviDir(V{q});
            for a = 1:numel(A)
                [~, nm] = fileparts(A(a).name);
                vf.(matlab.lang.makeValidName(lower(nm))) = fullfile(A(a).folder, A(a).name);
            end
        end
    end

    out = cell(numel(L), 1);
    for k = 1:numel(L)
        f = fullfile(L(k).folder, L(k).name);
        [tr, nodes, nAn] = readDlc(f, opt.MinLikelihood);
        nSw = NaN;
        if opt.Relink, [tr, nSw] = relink(tr, nodes); end
        o = fullfile(outFolder, [vid{k} '.analysis.h5']);
        if exist(o, 'file'), delete(o); end
        h5create(o, '/tracks', size(tr), 'Datatype', 'double');
        h5write(o, '/tracks', tr);
        writeStr(o, '/node_names', sleapNames(nodes));
        writeStr(o, '/track_names', arrayfun(@(a) sprintf('track_%d', a - 1), 1:nAn, 'UniformOutput', false));
        writeStr(o, '/video_path', {[vid{k} '.avi']});
        found = mean(any(isfinite(squeeze(tr(:, 1, 1, :))), 2));
        msg = '';
        key = matlab.lang.makeValidName(lower(vid{k}));
        if isfield(vf, key)
            n = videoFrames(vf.(key));
            if n ~= size(tr, 1), msg = sprintf('  <- video has %d frames!', n); else, msg = '  (= video)'; end
        elseif ~isempty(opt.Videos)
            msg = '  (video not found)';
        end
        fprintf('  %-40s %6d frames, %d animals, %.0f%% of frames with an animal, %s DLC label changes fixed%s\n', ...
                vid{k}, size(tr, 1), nAn, 100 * found, num2str(nSw), msg);
        out{k} = o;
    end
    fprintf('Saved in %s\n', outFolder);
end


function [tr, nodes, nAn] = readDlc(f, minL)
    fid = fopen(f); h = cell(1, 4);
    for r = 1:4, h{r} = strsplit(strtrim(fgetl(fid)), ','); end
    fclose(fid);
    ind = h{2}(2:end); bp = h{3}(2:end); co = h{4}(2:end);
    try
        M = readmatrix(f, 'NumHeaderLines', 4);
    catch
        M = dlmread(f, ',', 4, 0);
    end
    an = unique(ind, 'stable'); nodes = unique(bp, 'stable');
    nAn = numel(an); nN = numel(nodes); nFr = size(M, 1);
    tr = nan(nFr, nN, 2, nAn);
    for a = 1:nAn
        for n = 1:nN
            jx = find(strcmp(ind, an{a}) & strcmp(bp, nodes{n}) & strcmp(co, 'x'), 1);
            jy = find(strcmp(ind, an{a}) & strcmp(bp, nodes{n}) & strcmp(co, 'y'), 1);
            jl = find(strcmp(ind, an{a}) & strcmp(bp, nodes{n}) & strcmp(co, 'likelihood'), 1);
            if isempty(jx) || isempty(jy), continue; end
            x = M(:, jx + 1); y = M(:, jy + 1);
            if ~isempty(jl), bad = ~(M(:, jl + 1) >= minL); x(bad) = NaN; y(bad) = NaN; end
            tr(:, n, 1, a) = x; tr(:, n, 2, a) = y;              % same pixel convention as SLEAP
        end
    end
end


function writeStr(o, ds, c)
    h5create(o, ds, numel(c), 'Datatype', 'string');
    h5write(o, ds, string(c(:)));
end


function n = sleapNames(n)
% DeepLabCut node names -> the names used in the SLEAP project
    map = {'l-eye', 'left eye'; 'r-eye', 'right eye'; 'tectum', 'tectum'; 'gut', 'gut'};
    for k = 1:numel(n)
        j = find(strcmpi(map(:, 1), n{k}), 1);
        if ~isempty(j), n{k} = map{j, 2}; end
    end
end


function [out, nChanged] = relink(tr, nodes)
% frames x nodes x 2 x animals -> same, with animals re-assigned frame by frame
    [nFr, nN, ~, nA] = size(tr);
    it = find(strcmpi(nodes, 'tectum'), 1); ig = find(strcmpi(nodes, 'gut'), 1);
    if isempty(it), it = 1; end
    % typical body length, then drop points far from their tectum
    if ~isempty(ig)
        d = hypot(tr(:, it, 1, :) - tr(:, ig, 1, :), tr(:, it, 2, :) - tr(:, ig, 2, :));
        L = median(d(isfinite(d)));
        if isfinite(L)
            for n = setdiff(1:nN, it)
                dd = hypot(tr(:, n, 1, :) - tr(:, it, 1, :), tr(:, n, 2, :) - tr(:, it, 2, :));
                bad = repmat(dd > 2 * L, [1 1 2 1]);
                x = tr(:, n, :, :); x(bad) = NaN; tr(:, n, :, :) = x;
            end
        end
    end
    % position of each detection: tectum, else mean of its points
    P = nan(nFr, 2, nA);
    for a = 1:nA
        for c = 1:2
            t = tr(:, it, c, a); m = mean(tr(:, :, c, a), 2, 'omitnan');
            t(~isfinite(t)) = m(~isfinite(t)); P(:, c, a) = t;
        end
    end
    perm = perms(1:nA); nP = size(perm, 1);
    lin = (perm - 1) * nA + repmat(1:nA, nP, 1);   % indices into the nA x nA cost matrix (track, detection)
    out = nan(size(tr)); last = nan(nA, 2); assign = 1:nA; nChanged = 0;
    for f = 1:nFr
        D = squeeze(P(f, :, :))';                  % detections x 2
        if nA == 1, D = D(:)'; end
        C = 50 * ones(nA);                         % unknown (no last position or no detection): neutral
        for t = 1:nA
            if any(~isfinite(last(t, :))), continue; end
            ok = all(isfinite(D), 2);
            C(t, ok) = hypot(D(ok, 1) - last(t, 1), D(ok, 2) - last(t, 2));
        end
        [~, b] = min(sum(C(lin), 2));
        newA = perm(b, :);                         % track t takes detection newA(t)
        if f > 1 && ~isequal(newA, assign), nChanged = nChanged + 1; end
        assign = newA;
        for t = 1:nA
            out(f, :, :, t) = tr(f, :, :, assign(t));
            if all(isfinite(D(assign(t), :))), last(t, :) = D(assign(t), :); end
        end
    end
end
