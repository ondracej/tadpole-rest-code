function T = playbackFrames(folder, logFile, varargin)
%PLAYBACKFRAMES  Map logged playback times to frame numbers of a recording.
%
%   T = playbackFrames(sampleFolder, logFile)
%   T = playbackFrames(sampleFolder, logFile, 'Name', Value, ...)
%
%   sampleFolder  folder with sample TIFFs from the START and the END of the
%                 recording, named ..._<frame number>.tif
%   logFile       playback log with lines like "Sound at time 21:43:47.892"
%
%   How it works
%     The sample files give pairs (frame number, "Date modified" time) at
%     the start and at the end of the recording, hours apart. A straight
%     line through all of them gives the clock time of every frame number,
%     with the file-writing rate measured over the whole recording. Each
%     logged sound time is then converted to a frame number. The window
%     around it covers the uncertainty from the timestamp resolution
%     (whole-second file times -> about +/-0.35 s, i.e. +/-4 frames at
%     10 files/s) plus any extra margin you specify. It does NOT cover a
%     clock difference between the playback PC and the camera PC, or a
%     delay between image capture and the file being written; use
%     'ClockOffset' / 'ExtraWindow' for those.
%
%     This is only valid if files were written at a steady rate (no
%     slowdowns). The function checks this: the measured rate must be
%     within 0.5% of 'NominalFilesPerSec'.
%
%   Options
%     'ClockOffset'   seconds to ADD to the log times to get camera-clock
%                     time, if the playback PC and camera PC clocks differ
%                     (default 0 = same clock)
%     'ExtraWindow'   extra margin in seconds on each side (default 0)
%     'TimeZone'      time zone of the log and folder names
%                     (default 'Europe/Berlin'; handles summer time)
%     'NominalFilesPerSec'  default 10
%     'Pattern'       default '*.tif*'
%     'WikiFormat'    'html' (default: table opened in browser to copy into
%                     Confluence), 'confluence', 'markdown' or 'none'
%     'OutCsv'        file name to also save the table as CSV (default '')
%
%   Output: struct with fields per playback
%     playback, logTime, estFrame, firstFrame, lastFrame, minutesIn,
%     inRecording
%
%   Frame numbers are the TIFF file numbers (10 files/s, incl. duplicates).
%   For a video that contains only the unique images (~2 fps), divide by
%   ~5: uniqueFrame ~ fileFrame * (new frames / all frames).

    p = inputParser;
    p.addParameter('ClockOffset', 0);
    p.addParameter('ExtraWindow', 0);
    p.addParameter('TimeZone', 'Europe/Berlin');
    p.addParameter('NominalFilesPerSec', 10);
    p.addParameter('Pattern', '*.tif*');
    p.addParameter('WikiFormat', 'html');
    p.addParameter('OutCsv', '');
    p.parse(varargin{:});
    opt = p.Results;

    % ---- sample files: frame numbers and timestamps ----------------------
    files = dir(fullfile(folder, opt.Pattern));
    files = files(~[files.isdir]);
    n = numel(files);
    if n < 10
        error('playbackFrames:files', 'Only %d files in %s', n, folder);
    end
    num = nan(n, 1); tUtc = nan(n, 1);
    for i = 1:n
        [~, base] = fileparts(files(i).name);
        tok = regexp(base, '\d+', 'match');
        num(i) = str2double(tok{end});
        tUtc(i) = double(javaObject('java.io.File', ...
                  fullfile(folder, files(i).name)).lastModified()) / 1000;
    end
    [num, o] = sort(num); tUtc = tUtc(o);

    % ---- line fit: time = a + b * frameNumber ---------------------------
    X = [ones(n, 1), num];
    c = X \ tUtc;
    a = c(1); b = c(2);
    rate = 1 / b;
    res = tUtc - X * c;
    wholeSec = all(abs(tUtc - round(tUtc)) < 1e-6);
    % Uncertainty of "true time" relative to the fitted line.
    % Whole-second stamps are either truncated (true = stamp + [0,1)) or
    % rounded (true = stamp + [-0.5,0.5]); a line through them therefore
    % lies 0.5 s (truncated) or 0 s (rounded) below the true times. So
    % true = line + [0, 0.5*q]  ->  centre +q/4, half-width q/4.
    % Plus the precision of the fit itself (~3 SE, at least 0.05 s).
    fitSE = sqrt(sum(res .^ 2) / (n - 2) / n);
    if wholeSec
        q = 1;
        shift = q / 4;
        halfQ = q / 4 + max(0.05, 3 * fitSE);
    else
        q = max(0.01, 2 * std(res));
        shift = 0;
        halfQ = q + max(0.05, 3 * fitSE);
    end
    if numel(unique(round(diff(num)))) > 1 && max(diff(num)) < 2 * n
        warning('playbackFrames:blocks', 'Sample does not look like start + end blocks.');
    end

    fprintf('\n%s\n', folder);
    fprintf('  Frames %d-%d, measured file rate %.4f files/s (nominal %g)\n', ...
            num(1), num(end), rate, opt.NominalFilesPerSec);
    if abs(rate / opt.NominalFilesPerSec - 1) > 0.005
        warning('playbackFrames:rate', ...
            ['File rate %.3f differs from %g files/s by more than 0.5%%: the camera ', ...
             'slowed down somewhere, so frame numbers between the sample blocks ', ...
             'cannot be mapped to time reliably. Windows below are NOT trustworthy.'], ...
             rate, opt.NominalFilesPerSec);
    end
    fprintf('  Timestamp resolution: %s -> window +/- %.2f s (+/- %.1f frames) + ExtraWindow\n', ...
            ternary(wholeSec, 'whole seconds', 'sub-second'), halfQ, halfQ * rate);

    % ---- session start in local time, check against folder name ----------
    tStart = a + b * num(1);
    startLocal = utc2local(tStart, opt.TimeZone);
    fprintf('  Frame %d at %s (local)\n', num(1), datestr(startLocal, 'yyyy-mm-dd HH:MM:SS'));
    tok = regexp(folder, '(\d{8})_(\d{2})-(\d{2})', 'tokens');
    if ~isempty(tok)
        tk = tok{end};
        nameTime = datenum(tk{1}, 'yyyymmdd') + str2double(tk{2}) / 24 + ...
                   str2double(tk{3}) / 1440;
        dmin = (startLocal - nameTime) * 1440;
        fprintf('  Folder name says %s -> first frame %+.1f min later\n', ...
                datestr(nameTime, 'yyyy-mm-dd HH:MM'), dmin);
        if dmin < -1 || dmin > 30
            warning('playbackFrames:tz', ...
                ['First frame time and folder-name time differ by %.0f min. Check the ', ...
                 'time zone / camera clock before trusting the windows.'], dmin);
        end
    end
    endLocal = utc2local(a + b * num(end), opt.TimeZone);
    fprintf('  Frame %d at %s (local), recording >= %.2f h\n', num(end), ...
            datestr(endLocal, 'yyyy-mm-dd HH:MM:SS'), (num(end) - num(1)) * b / 3600);

    % ---- playback log -----------------------------------------------------
    txt = fileread(logFile);
    tk = regexp(txt, 'Sound at time\s+(\d{1,2}):(\d{2}):(\d{2}(?:\.\d+)?)', 'tokens');
    if isempty(tk)
        error('playbackFrames:log', 'No "Sound at time hh:mm:ss" lines in %s', logFile);
    end
    np = numel(tk);
    logLocal = nan(np, 1);
    day = floor(startLocal);
    prev = startLocal - 1 / 24;
    for k = 1:np
        tod = (str2double(tk{k}{1}) + str2double(tk{k}{2}) / 60 + ...
               str2double(tk{k}{3}) / 3600) / 24;
        cand = day + tod;
        while cand < prev          % passed midnight
            day = day + 1;
            cand = day + tod;
        end
        logLocal(k) = cand;
        prev = cand;
    end

    % ---- convert to frames -------------------------------------------------
    half = halfQ + opt.ExtraWindow;
    T = struct('playback', {}, 'logTime', {}, 'estFrame', {}, 'firstFrame', {}, ...
               'lastFrame', {}, 'minutesIn', {}, 'inRecording', {});
    for k = 1:np
        tU = local2utc(logLocal(k), opt.TimeZone) + opt.ClockOffset;
        f  = (tU - shift - a) / b;
        T(k).playback   = k;
        T(k).logTime    = datestr(logLocal(k), 'yyyy-mm-dd HH:MM:SS.FFF');
        T(k).estFrame   = round(f);
        T(k).firstFrame = floor(f - half / b);
        T(k).lastFrame  = ceil(f + half / b);
        T(k).minutesIn  = (tU - tStart) / 60;
        T(k).inRecording = f >= num(1) && f <= num(end);
    end

    % ---- report -------------------------------------------------------------
    fprintf('\n  %3s  %-23s %10s %21s %9s\n', '#', 'Log time', 'Est frame', ...
            'Window (frames)', 'Min in');
    for k = 1:np
        flag = '';
        if ~T(k).inRecording, flag = '  <- outside sampled span'; end
        fprintf('  %3d  %-23s %10d %10d-%-10d %9.1f%s\n', k, T(k).logTime, ...
                T(k).estFrame, T(k).firstFrame, T(k).lastFrame, T(k).minutesIn, flag);
    end
    if any(~[T.inRecording])
        fprintf(['  NOTE: playbacks marked "outside" are before the first or after the last\n', ...
                 '        sampled frame; check that this log belongs to this recording.\n']);
    end

    hdr = {'#', 'Log time', 'Est. frame', 'First frame', 'Last frame', 'Minutes in'};
    rows = cell(np, numel(hdr));
    for k = 1:np
        rows(k, :) = {sprintf('%d', k), T(k).logTime, sprintf('%d', T(k).estFrame), ...
                      sprintf('%d', T(k).firstFrame), sprintf('%d', T(k).lastFrame), ...
                      sprintf('%.1f', T(k).minutesIn)};
    end
    writeTable(hdr, rows, opt, folder);

    if ~isempty(opt.OutCsv)
        fid = fopen(opt.OutCsv, 'w');
        fprintf(fid, '%s\n', strjoin(hdr, ','));
        for k = 1:np
            fprintf(fid, '%s\n', strjoin(rows(k, :), ','));
        end
        fclose(fid);
        fprintf('  Saved %s\n', opt.OutCsv);
    end
end


% -------------------------------------------------------------------------
function dn = utc2local(tPosix, tz)
% POSIX seconds (UTC) -> local datenum, with daylight saving time.
    zone = javaMethod('getTimeZone', 'java.util.TimeZone', tz);
    offMs = double(zone.getOffset(round(tPosix * 1000)));
    dn = datenum(1970, 1, 1) + (tPosix + offMs / 1000) / 86400;
end


function tPosix = local2utc(dn, tz)
% Local datenum -> POSIX seconds (UTC).
    zone = javaMethod('getTimeZone', 'java.util.TimeZone', tz);
    guess = (dn - datenum(1970, 1, 1)) * 86400;
    offMs = double(zone.getOffset(round(guess * 1000)));
    tPosix = guess - offMs / 1000;
    offMs2 = double(zone.getOffset(round(tPosix * 1000)));   % near DST switch
    tPosix = guess - offMs2 / 1000;
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function writeTable(hdr, rows, opt, folder)
    nl = sprintf('\n');
    [~, sess] = fileparts(fileparts(fullfile(folder, 'x')));
    if any(strcmpi(sess, {'raw', 'tif', 'tiff'}))
        [~, sess] = fileparts(fileparts(fullfile(folder)));
    end
    switch lower(opt.WikiFormat)
        case 'none'
            return
        case 'markdown'
            txt = ['| ', strjoin(hdr, ' | '), ' |', nl, '|', repmat('---|', 1, numel(hdr)), nl];
            for k = 1:size(rows, 1)
                txt = [txt, '| ', strjoin(rows(k, :), ' | '), ' |', nl]; %#ok<AGROW>
            end
            fprintf('\n%s', txt);
        case 'confluence'
            txt = ['|| ', strjoin(hdr, ' || '), ' ||', nl];
            for k = 1:size(rows, 1)
                txt = [txt, '| ', strjoin(rows(k, :), ' | '), ' |', nl]; %#ok<AGROW>
            end
            fprintf('\n%s', txt);
        case 'html'
            txt = ['<!DOCTYPE html><html><head><meta charset="utf-8">', ...
                   '<title>Playback frames</title><style>', ...
                   'body{font-family:sans-serif;margin:24px}', ...
                   'table{border-collapse:collapse}', ...
                   'th,td{border:1px solid #999;padding:4px 8px;text-align:right}', ...
                   'th{background:#eee}</style></head><body>', nl, ...
                   '<h3>', sess, '</h3>', nl, '<table><tr><th>', ...
                   strjoin(hdr, '</th><th>'), '</th></tr>', nl];
            for k = 1:size(rows, 1)
                txt = [txt, '<tr><td>', strjoin(rows(k, :), '</td><td>'), ...
                       '</td></tr>', nl]; %#ok<AGROW>
            end
            txt = [txt, '</table></body></html>', nl];
            f = fullfile(tempdir, ['playbackFrames_', sess, '.html']);
            fid = fopen(f, 'w', 'n', 'UTF-8'); fwrite(fid, txt, 'char'); fclose(fid);
            fprintf('\n  Table written to %s\n', f);
            try
                web(['file:///', strrep(f, '\', '/')], '-browser');
            catch
            end
    end
    try
        if ~strcmpi(opt.WikiFormat, 'html'), clipboard('copy', txt); end
    catch
    end
end
