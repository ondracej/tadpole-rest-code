function T = cleanEarphoneDetections(h5In, h5Out, videoDir, zoneFile, varargin)
%CLEANEARPHONEDETECTIONS  Remove SLEAP detections on the earphone (group 3-A,
%night of 3-4 August 2019, tracked at peak threshold 0.1).
%
%   T = cleanEarphoneDetections(h5In, h5Out, videoDir, zoneFile)
%   T = cleanEarphoneDetections([d 'Videos\Dark\H5_thr0.1'], [d 'Videos\Dark\H5_thr0.1_clean'], ...
%                               [d 'Videos\Dark\Brightened'], [d 'Videos\Dark\earphoneZones.mat'])
%
%   The earphone drifts between videos, so its outline is drawn once per
%   video on the darkest-pixel image of 10 frames of that video (the
%   earphone is the darkest object; animals move and fade out). Outlines are
%   saved in zoneFile (struct 'zones', one field per video, e.g. zones.v006
%   = [x y] polygon in pixels) and reused when the function is run again.
%
%   A detection (one instance in one frame) is removed when the mean of its
%   points lies inside the outline widened by 'MarginPx' AND its instance
%   score is below 'MinScore'. Real animals at the earphone usually have
%   high scores; false detections on its edges have low scores (score
%   histogram: low scores are concentrated at the earphone, with a dip near
%   0.65). Removed instances are set to NaN in /tracks, to 0 in
%   /track_occupancy and to NaN in the score datasets. All other datasets
%   are copied unchanged.
%
%   Options
%     'MarginPx'  widening of the outline (default 40 px, about 8 mm at 5.05 px/mm)
%     'MinScore'  instance score below which a detection near the earphone is removed (0.65)
%     'NFrames'   frames used for the darkest-pixel image (10)
%     'Redraw'    true = draw the outlines again (false)
%
%   T: one row per video with the number of detections before, removed, and
%   the share removed (%). The paper reports 6-34% removed per video.

    p = inputParser;
    p.addParameter('MarginPx', 40);
    p.addParameter('MinScore', 0.65);
    p.addParameter('NFrames', 10);
    p.addParameter('Redraw', false);
    p.parse(varargin{:});
    o = p.Results;

    if ~isfolder(h5Out), mkdir(h5Out); end
    zones = struct();
    if isfile(zoneFile) && ~o.Redraw
        S = load(zoneFile, 'zones'); zones = S.zones;
    end

    f = dir(fullfile(h5In, '*.h5'));
    T = table('Size', [numel(f) 5], 'VariableTypes', {'string', 'string', 'double', 'double', 'double'}, ...
              'VariableNames', {'file', 'video', 'detections', 'removed', 'removedPct'});
    for i = 1:numel(f)
        src = fullfile(h5In, f(i).name);
        tok = regexp(f(i).name, '_(\d{3})', 'tokens');
        vid = tok{end}{1};
        key = ['v' vid];

        % ---- outline of the earphone for this video
        if ~isfield(zones, key)
            v = dir(fullfile(videoDir, ['*' vid '*']));
            vr = VideoReader(fullfile(videoDir, v(1).name));
            idx = round(linspace(1, vr.NumFrames, o.NFrames));
            im = [];
            for k = idx
                fr = read(vr, k);
                if size(fr, 3) == 3, fr = rgb2gray(fr); end
                if isempty(im), im = fr; else, im = min(im, fr); end
            end
            hf = figure('Name', sprintf('Video %s: outline the earphone, double-click to finish', vid));
            imshow(im, []);
            h = drawpolygon('Color', 'r');
            wait(h);
            zones.(key) = h.Position;
            close(hf);
            save(zoneFile, 'zones');
        end
        zone = polybuffer(polyshape(zones.(key)), o.MarginPx);

        % ---- read, filter, write
        tr  = h5read(src, '/tracks');                   % frames x nodes x 2 x tracks
        sc  = h5read(src, '/instance_scores');          % frames x tracks (or transposed)
        if size(sc, 1) ~= size(tr, 1), sc = sc'; end
        cx = squeeze(mean(tr(:, :, 1, :), 2, 'omitnan'));   % frames x tracks
        cy = squeeze(mean(tr(:, :, 2, :), 2, 'omitnan'));
        if isvector(cx), cx = cx(:); cy = cy(:); end
        det = ~isnan(cx);
        inZ = false(size(cx));
        inZ(det) = isinterior(zone, cx(det), cy(det));
        rm = inZ & sc < o.MinScore;

        dst = fullfile(h5Out, f(i).name);
        copyfile(src, dst);
        fileattrib(dst, '+w');
        tr2 = tr;
        for j = 1:size(rm, 2)
            tr2(rm(:, j), :, :, j) = NaN;
        end
        h5write(dst, '/tracks', tr2);
        sc(rm) = NaN;
        sc0 = h5read(src, '/instance_scores');
        if size(sc0, 1) ~= size(tr, 1), h5write(dst, '/instance_scores', sc');
        else, h5write(dst, '/instance_scores', sc); end
        try
            ps = h5read(src, '/point_scores');          % frames x nodes x tracks
            for j = 1:size(rm, 2), ps(rm(:, j), :, j) = NaN; end
            h5write(dst, '/point_scores', ps);
        catch
        end
        try
            occ = h5read(src, '/track_occupancy');
            tp = size(occ, 1) ~= size(tr, 1);
            if tp, occ = occ'; end
            occ(rm) = 0;
            if tp, occ = occ'; end
            h5write(dst, '/track_occupancy', occ);
        catch
        end

        T(i, :) = {string(f(i).name), string(vid), nnz(det), nnz(rm), 100 * nnz(rm) / max(nnz(det), 1)};
        fprintf('%s: %d of %d detections removed (%.1f%%)\n', vid, nnz(rm), nnz(det), T.removedPct(i));
    end
end
