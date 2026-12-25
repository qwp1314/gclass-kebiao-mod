/**
 * GDBTU (广东工商职业技术大学) Kingo PC Timetable Parser & Auto-Sync Helper
 * Version: 2026.12.22.1
 *
 * Runs locally inside the Flutter InAppWebView. Zero credentials or PII are ever
 * collected or transmitted outside the device.
 */
(function (root) {
  'use strict';

  function decodeHtmlEntities(str) {
    if (!str) return '';
    return String(str)
      .replace(/&nbsp;|&ensp;|&emsp;|&thinsp;/gi, ' ')
      .replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCharCode(parseInt(hex, 16)))
      .replace(/&#(\d+);/g, (_, dec) => String.fromCharCode(parseInt(dec, 10)))
      .replace(/&amp;/gi, '&')
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&quot;/gi, '"')
      .replace(/&#39;/gi, "'")
      .trim();
  }

  function stripTags(html) {
    return decodeHtmlEntities(String(html || '').replace(/<[^>]+>/g, ''));
  }

  /**
   * Expand Kingo week expression such as:
   *   "1-4,7-17" -> [1,2,3,4,7,...,17]
   *   "1-3,6-10,12-16", parity="双" -> [2,6,8,10,12,14,16]
   *   "6" -> [6]
   *
   * Kingo is not consistent about separators: depending on the page/version it
   * writes "1-16", "1~16", "1～16", "1至16", appends a "周" suffix, or folds the
   * parity into the expression ("1-16单周"). Treat all of them as the same
   * range so a course is never dropped because of spelling.
   */
  function expandWeeks(weeksRaw, parityHint) {
    if (!weeksRaw) return [];
    const cleaned = String(weeksRaw)
      .replace(/周/g, '')
      .replace(/[~～—–－至]/g, '-')
      .replace(/[（）()]/g, '')
      .trim();
    const set = new Set();
    const parts = cleaned.split(/[,，、\s]+/).filter(Boolean);

    for (const part of parts) {
      // A token may carry its own parity, e.g. "1-16单" from "1-16单周".
      const token = part.match(/^(\d+)(?:-(\d+))?(单|双)?$/);
      if (!token) continue;
      const start = parseInt(token[1], 10);
      const end = token[2] ? parseInt(token[2], 10) : start;
      const localParity = token[3] || '';
      if (isNaN(start) || isNaN(end) || start > end) continue;
      for (let w = start; w <= end; w++) {
        if (localParity === '单' && w % 2 === 0) continue;
        if (localParity === '双' && w % 2 === 1) continue;
        set.add(w);
      }
    }

    let list = Array.from(set).sort((a, b) => a - b);
    const hint = String(parityHint || '').replace(/[周\s（）()]/g, '');
    if (hint === '单' || hint === 'odd') {
      list = list.filter((w) => w % 2 === 1);
    } else if (hint === '双' || hint === 'even') {
      list = list.filter((w) => w % 2 === 0);
    }
    return list;
  }

  /**
   * Parse a single course <div> block inside a Kingo 2D grid <td> cell.
   * Verified live HTML pattern:
   *   <font style="font-weight: bolder">大学英语（三）</font>教师 1-3,6-10,12-16 双 [1-2]信义楼304
   *   <font style="font-weight: bolder">认知实习与社会实践</font>教师 6[1-4]校外实习基地10
   */
  function parseCourseBlockHtml(blockHtml, dayOfWeek) {
    if (!blockHtml || /class=["']?div_nokb["']?/i.test(blockHtml)) {
      return null;
    }

    const fontMatch = blockHtml.match(/<font[^>]*>([\s\S]*?)<\/font>/i);
    if (!fontMatch) {
      return null;
    }

    const courseName = stripTags(fontMatch[1]).trim();
    if (!courseName) return null;

    const restHtml = blockHtml.slice(fontMatch.index + fontMatch[0].length);
    const restText = stripTags(restHtml).replace(/\s+/g, ' ').trim();

    // Match: [optional teacher + space] <weeks> [周] [(]单|双[)] [周] [<start>(-<end>)] <location>
    // Weeks accept -, ~, ～, —, –, 至 as range separators and a trailing 周;
    // parity may be wrapped in half- or full-width parentheses.
    const detailRegex =
      /^(?:(.*?)\s+)?((?:\d+(?:[-~～—–－至]\d+)?)(?:[,，、]\d+(?:[-~～—–－至]\d+)?)*)\s*周?\s*(?:[（(]?\s*(单|双)\s*周?\s*[）)]?\s*周?)?\s*[\[［](\d+)(?:[-~～](\d+))?[\]］](.*)$/;
    const m = restText.match(detailRegex);
    if (!m) {
      return null;
    }

    const teacher = (m[1] || '').trim();
    const weeksRaw = (m[2] || '').trim();
    const parityChar = (m[3] || '').trim();
    const startPeriod = parseInt(m[4], 10);
    const endPeriod = m[5] ? parseInt(m[5], 10) : startPeriod;
    const location = (m[6] || '').trim();

    const weeks = expandWeeks(weeksRaw, parityChar);
    if (!weeks.length || isNaN(startPeriod) || isNaN(endPeriod)) {
      return null;
    }

    const parity = parityChar === '单' ? 'odd' : parityChar === '双' ? 'even' : 'all';
    const weeksDisplay = weeksRaw.replace(/周/g, '').trim();
    const weeksText = parityChar ? `${weeksDisplay} ${parityChar}周` : `${weeksDisplay}周`;

    return {
      name: courseName,
      teacher,
      dayOfWeek, // 1=Mon .. 7=Sun
      startPeriod,
      endPeriod,
      weeks,
      weeksText,
      parity,
      location,
      courseCode: '',
      credits: '',
      classCode: '',
      courseType: '',
      selectionStatus: '',
      isAutoExempt: false,
    };
  }

  /**
   * Parse Table 1 (2D timetable grid) + Table 2 (bottom course summary)
   * from a live Document (iframe contentDocument) OR from raw HTML string (for Node tests).
   */
  function parseKingoReportDocument(doc) {
    const tables = Array.from(doc.querySelectorAll('table'));
    let gridTable = null;
    let summaryTable = null;

    for (const tbl of tables) {
      const text = (tbl.textContent || '').replace(/\s+/g, '');
      if (!gridTable && text.includes('星期一') && text.includes('星期日')) {
        gridTable = tbl;
      } else if (!summaryTable && text.includes('上课班级代码') && text.includes('上课时间地点')) {
        summaryTable = tbl;
      }
    }

    const courses = [];
    const seenKeys = new Set();

    if (gridTable) {
      const rows = Array.from(gridTable.querySelectorAll('tr'));
      for (const row of rows) {
        const tds = Array.from(row.querySelectorAll('td'));
        if (tds.length < 7) continue;

        // Skip header row containing 星期一..星期日
        const rowHeaderCheck = tds[tds.length - 7].textContent || '';
        if (rowHeaderCheck.includes('星期一')) continue;

        // Because 上午/下午 use rowspan="2", row cell counts alternate 9 and 8.
        // The 7 weekday cells (Mon..Sun) are ALWAYS the last 7 <td> elements.
        const weekdayCells = tds.slice(-7);
        for (let dayIdx = 0; dayIdx < 7; dayIdx++) {
          const dayOfWeek = dayIdx + 1;
          const cell = weekdayCells[dayIdx];
          const divs = Array.from(cell.querySelectorAll('div'));

          if (divs.length > 0) {
            for (const div of divs) {
              const parsed = parseCourseBlockHtml(div.outerHTML, dayOfWeek);
              if (!parsed) continue;
              const dedupKey = [
                parsed.dayOfWeek,
                parsed.startPeriod,
                parsed.endPeriod,
                parsed.name,
                parsed.teacher,
                parsed.weeks.join(','),
                parsed.location,
              ].join('|');
              if (!seenKeys.has(dedupKey)) {
                seenKeys.add(dedupKey);
                courses.push(parsed);
              }
            }
          } else {
            const parsed = parseCourseBlockHtml(cell.innerHTML, dayOfWeek);
            if (parsed) {
              const dedupKey = [
                parsed.dayOfWeek,
                parsed.startPeriod,
                parsed.endPeriod,
                parsed.name,
                parsed.teacher,
                parsed.weeks.join(','),
                parsed.location,
              ].join('|');
              if (!seenKeys.has(dedupKey)) {
                seenKeys.add(dedupKey);
                courses.push(parsed);
              }
            }
          }
        }
      }
    }

    // Parse Table 2 summary for courseCode, credits, and unslotted/online courses
    const summaryByName = new Map();
    const unslottedCourses = [];
    const slottedNames = new Set(courses.map((c) => c.name));

    if (summaryTable) {
      const rows = Array.from(summaryTable.querySelectorAll('tr'));
      for (const row of rows) {
        const tds = Array.from(row.querySelectorAll('td')).map((td) =>
          (td.textContent || '').replace(/\s+/g, ' ').trim()
        );
        if (tds.length < 8) continue;
        if (tds[0].includes('上课班级代码')) continue;

        const classCode = tds[0];
        const rawCourse = tds[1]; // e.g. "[0006210]大学美育"
        const hours = tds[2];
        const credits = tds[3];
        const courseType = tds[4];
        const rawTeacher = tds[5].replace(/^\[[^\]]+\]/, '').trim();
        const status = tds[6];
        const timeLocation = tds[7];

        const codeMatch = rawCourse.match(/^\[([^\]]+)\](.*)$/);
        const courseCode = codeMatch ? codeMatch[1].trim() : '';
        const name = codeMatch ? codeMatch[2].trim() : rawCourse;

        if (!name) continue;
        summaryByName.set(name, {
          classCode,
          courseCode,
          hours,
          credits,
          courseType,
          selectionStatus: status,
          teacher: rawTeacher,
        });

        if (!slottedNames.has(name)) {
          unslottedCourses.push({
            name,
            courseCode,
            classCode,
            teacher: rawTeacher,
            credits,
            hours,
            courseType,
            status,
            timeLocation,
          });
        }
      }
    }

    // Enrich slotted courses with courseCode / credits / classCode / courseType (初修/重修/免听)
    for (const c of courses) {
      const meta = summaryByName.get(c.name);
      if (meta) {
        c.courseCode = meta.courseCode;
        c.credits = meta.credits;
        c.classCode = meta.classCode;
        c.courseType = meta.courseType || '';
        c.selectionStatus = meta.selectionStatus || '';
        c.isAutoExempt =
          c.courseType.includes('免听') || c.selectionStatus.includes('免听');
      }
    }

    // Sort cleanly by dayOfWeek, startPeriod, name
    courses.sort((a, b) => {
      if (a.dayOfWeek !== b.dayOfWeek) return a.dayOfWeek - b.dayOfWeek;
      if (a.startPeriod !== b.startPeriod) return a.startPeriod - b.startPeriod;
      return a.name.localeCompare(b.name, 'zh-CN');
    });

    return { courses, unslottedCourses };
  }

  /**
   * Parse a Kingo list-view timetable HTML string (GBK already decoded by caller).
   *
   * Verified on GDBTU Kingo list endpoint:
   *   GET ../wsxk/xkjg.ckdgxsxdkchj_data10319.jsp?params=Base64(xn=2026&xq=0&xh=学号)
   *
   * Unlike the 2D grid, this table has one row per course and a "上课时间地点"
   * column with entries joined by full-width semicolons:
   *   1-5,7-16周 三[7-8] 教学楼2-211 传感器与检测技术实验室(55)
   *   1-16周                       <- online / time-TBD course
   */
  function parseKingoListTimeLocationSegment(segment) {
    const text = String(segment || '')
      .replace(/\u00a0/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    if (!text) return null;

    // Locate "{星期}[节次]" first; everything before it is the week expression.
    const m = text.match(
      /(?:^|\s)(?:星期|周)?([一二三四五六日天])\s*[\[［]\s*(\d+)\s*(?:[-~～—–－至]\s*(\d+))?\s*[\]］]\s*(.*)$/
    );
    if (!m) return null;

    const before = text.slice(0, m.index).trim();
    if (!before) return null;

    let parity = '';
    const weeksClean = before
      .replace(/[（(]?\s*(单|双)\s*周?\s*[）)]?/g, (_, p) => {
        parity = p;
        return ' ';
      })
      .replace(/周/g, ' ')
      .trim();
    const weeks = expandWeeks(weeksClean, parity);
    if (!weeks.length) return null;

    const dayMap = {
      一: 1,
      二: 2,
      三: 3,
      四: 4,
      五: 5,
      六: 6,
      日: 7,
      天: 7,
    };
    const dayOfWeek = dayMap[m[1]];
    const startPeriod = parseInt(m[2], 10);
    const endPeriod = m[3] ? parseInt(m[3], 10) : startPeriod;
    if (!dayOfWeek || isNaN(startPeriod) || isNaN(endPeriod) || startPeriod < 1 || endPeriod < startPeriod || endPeriod > 11) {
      return null;
    }

    // Trailing "(55)" / "（55）" is classroom capacity, not part of the room name.
    let location = (m[4] || '')
      .replace(/\s*[\(（]\s*\d+\s*[\)）]\s*$/, '')
      .replace(/\s+/g, ' ')
      .trim();

    const weeksDisplay = weeksClean.replace(/\s+/g, '');
    const weeksText = parity ? `${weeksDisplay} ${parity}周` : `${weeksDisplay}周`;
    return {
      dayOfWeek,
      startPeriod,
      endPeriod,
      weeks,
      weeksText,
      parity: parity === '单' ? 'odd' : parity === '双' ? 'even' : 'all',
      location,
    };
  }

  function parseKingoListHtml(html) {
    const raw = String(html || '');
    const tableRegex = /<table\b[^>]*>[\s\S]*?<\/table>/gi;
    let match;
    let tableHtml = '';
    let fallbackTable = '';
    while ((match = tableRegex.exec(raw)) !== null) {
      const block = match[0];
      if (block.includes('上课时间地点') && block.includes('选课状态')) {
        tableHtml = block;
        break;
      }
      if (!fallbackTable && block.includes('上课时间地点')) fallbackTable = block;
    }
    if (!tableHtml) tableHtml = fallbackTable;
    if (!tableHtml) return { courses: [], unslottedCourses: [] };

    const tbodyMatch = tableHtml.match(/<tbody\b[^>]*>([\s\S]*?)<\/tbody>/i);
    const rowSource = tbodyMatch
      ? tbodyMatch[1]
      : tableHtml.replace(/<thead\b[^>]*>[\s\S]*?<\/thead>/gi, '');
    const rows = rowSource.match(/<tr\b[^>]*>[\s\S]*?<\/tr>/gi) || [];

    const courses = [];
    const unslottedCourses = [];
    const seenKeys = new Set();
    const seenUnslotted = new Set();

    for (const row of rows) {
      const cellMatches = row.match(/<td\b[^>]*>[\s\S]*?<\/td>/gi) || [];
      if (cellMatches.length < 11) continue;
      // Ignore the hidden trace columns appended after the 12 visible columns.
      const cells = cellMatches.slice(0, 12).map((cell) =>
        decodeHtmlEntities(
          cell
            .replace(/^<td\b[^>]*>/i, '')
            .replace(/<\/td>$/i, '')
            .replace(/<br\s*\/?>/gi, ' ')
            .replace(/<[^>]+>/g, ' ')
        ).replace(/\s+/g, ' ').trim()
      );

      if (!cells[0] || cells[0].includes('上课班级')) continue;
      const rawCourse = cells[2] || '';
      if (!rawCourse) continue;

      const courseMatch = rawCourse.match(/^\[([^\]]+)\]\s*(.*)$/);
      const courseCode = courseMatch ? courseMatch[1].trim() : '';
      const name = (courseMatch ? courseMatch[2] : rawCourse).trim();
      if (!name) continue;

      const status = (cells[7] || '').trim();
      // Skip dropped / unselected rows when the platform includes them.
      if (status && !status.includes('选中')) continue;

      const teacher = (cells[6] || '')
        .replace(/\[[^\]]*\]/g, ' ')
        .replace(/\s+/g, ' ')
        .trim();
      const classCode = (cells[0] || '').trim();
      const hours = (cells[3] || '').trim();
      const credits = (cells[4] || '').trim();
      const courseType = (cells[5] || '').trim();
      const timeLocationRaw = (cells[10] || '').replace(/\s+/g, ' ').trim();
      const note = (cells[11] || '').trim();

      const segments = timeLocationRaw
        ? timeLocationRaw.split(/[；;\n]+/).map((x) => x.trim()).filter(Boolean)
        : [];
      const parsedSegments = segments
        .map(parseKingoListTimeLocationSegment)
        .filter(Boolean);

      if (parsedSegments.length > 0) {
        for (const seg of parsedSegments) {
          const dedupKey = [
            name,
            seg.dayOfWeek,
            seg.startPeriod,
            seg.endPeriod,
            seg.weeks.join(','),
            seg.location,
            teacher,
          ].join('|');
          if (seenKeys.has(dedupKey)) continue;
          seenKeys.add(dedupKey);
          courses.push({
            name,
            teacher,
            dayOfWeek: seg.dayOfWeek,
            startPeriod: seg.startPeriod,
            endPeriod: seg.endPeriod,
            weeks: seg.weeks,
            weeksText: seg.weeksText,
            parity: seg.parity,
            location: seg.location,
            courseCode,
            credits,
            classCode,
            courseType,
            selectionStatus: status,
            isAutoExempt: courseType.includes('免听') || status.includes('免听'),
            note,
          });
        }
      } else {
        // Online public-elective style rows only contain "1-16周": keep them as
        // unslotted courses instead of treating the row as a parse failure.
        const dedupKey = `${name}|${courseCode}|${timeLocationRaw}`;
        if (!seenUnslotted.has(dedupKey)) {
          seenUnslotted.add(dedupKey);
          unslottedCourses.push({
            name,
            courseCode,
            classCode,
            teacher,
            credits,
            hours,
            courseType,
            status,
            timeLocation: timeLocationRaw,
          });
        }
      }
    }

    courses.sort((a, b) => {
      if (a.dayOfWeek !== b.dayOfWeek) return a.dayOfWeek - b.dayOfWeek;
      if (a.startPeriod !== b.startPeriod) return a.startPeriod - b.startPeriod;
      return a.name.localeCompare(b.name, 'zh-CN');
    });

    return { courses, unslottedCourses };
  }

  function readKingoInputValue(doc, ids) {
    if (!doc) return '';
    for (const id of ids) {
      try {
        const el =
          doc.getElementById(id) ||
          doc.querySelector(`input[name="${id}"]`) ||
          doc.querySelector(`input#${id}`);
        if (!el) continue;
        const val =
          typeof el.value === 'string' && el.value
            ? el.value
            : el.getAttribute && el.getAttribute('value');
        if (val != null && String(val).trim()) return String(val).trim();
      } catch (_) {}
    }
    return '';
  }

  function parseSemesterFromSelect(sel) {
    if (!sel || !sel.options || !sel.options.length) return { xn: '', xq: '' };
    let opt = null;
    try {
      const idx = typeof sel.selectedIndex === 'number' && sel.selectedIndex >= 0
        ? sel.selectedIndex
        : 0;
      opt = sel.options[idx] || sel.options[0];
    } catch (_) {
      opt = sel.options[0];
    }
    if (!opt) return { xn: '', xq: '' };
    const text = String(opt.textContent || opt.text || '').trim();
    const val = String(opt.value || '').trim();

    const textMatch = text.match(/(\d{4})\s*[-–—~至]\s*(\d{4})\s*学年\s*第?\s*([一二12])\s*学期/);
    if (textMatch) {
      return {
        xn: textMatch[1],
        xq: /[一1]/.test(textMatch[3]) ? '0' : '1',
      };
    }
    const valMatch = val.match(/^(\d{4})(?:[-–—]?\d{4})?[-–—]?([01])$/);
    if (valMatch) {
      return { xn: valMatch[1], xq: valMatch[2] };
    }
    return { xn: '', xq: '' };
  }

  /**
   * Normalize a school term label to canonical "2026-2027学年第一学期".
   * The portal sometimes carries full-width spaces or "学年 第 一 学期".
   */
  function normalizeSemesterName(raw) {
    const text = String(raw || '').replace(/[（(]/g, '').replace(/[）)]/g, '').trim();
    if (!text) return '';
    const compact = text.replace(/\s+/g, '');
    const m = compact.match(/(\d{4})\s*[-–—~～至]\s*(\d{4})\s*学年\s*第?\s*([一二12])\s*学期/);
    if (m) {
      const term = /[一1]/.test(m[3]) ? '第一学期' : '第二学期';
      return `${m[1]}-${m[2]}学年${term}`;
    }
    return text;
  }

  function buildSemesterName(xn, xq) {
    const year = parseInt(String(xn || '').trim(), 10);
    if (isNaN(year) || year < 2000 || year > 2100) return '';
    const q = String(xq == null ? '' : xq).trim();
    let term = '';
    if (q === '0' || q === '一' || q.includes('第一')) term = '第一学期';
    else if (q === '1' || q === '二' || q.includes('第二')) term = '第二学期';
    if (!term) return '';
    return `${year}-${year + 1}学年${term}`;
  }

  function semesterNameFromDoc(doc) {
    if (!doc) return '';
    try {
      const yearterm = doc.getElementById && doc.getElementById('yearterm');
      const ytText = yearterm && String(yearterm.textContent || yearterm.innerText || '').trim();
      if (ytText) {
        const norm = normalizeSemesterName(ytText);
        if (/\d{4}-\d{4}学年第[一二]学期/.test(norm)) return norm;
      }
    } catch (_) {}
    try {
      const sel = doc.querySelector && doc.querySelector('select[name*="xnxq"], select#xnxq, select#sel_xnxq, select');
      if (sel && sel.options && sel.options.length) {
        const idx = typeof sel.selectedIndex === 'number' && sel.selectedIndex >= 0 ? sel.selectedIndex : 0;
        const opt = sel.options[idx] || sel.options[0];
        const txt = opt && String(opt.textContent || opt.text || '').trim();
        const norm = normalizeSemesterName(txt);
        if (/\d{4}-\d{4}学年第[一二]学期/.test(norm)) return norm;
      }
    } catch (_) {}
    return '';
  }

  function extractKingoListRequestParams(frame1Doc, reportDoc, fallbackSemesterName) {
    let xh = '';
    let xn = '';
    let xq = '';
    let semesterName = '';
    let xn1 = '';
    let xqLabel = '';

    for (const doc of [frame1Doc, reportDoc]) {
      if (!doc) continue;
      if (!xh) xh = readKingoInputValue(doc, ['xh']);
      if (!xn) xn = readKingoInputValue(doc, ['xn']);
      if (!xn1) xn1 = readKingoInputValue(doc, ['xn1']);
      if (xq === '') xq = readKingoInputValue(doc, ['xq_m', 'xq']);
      if (!xqLabel) xqLabel = readKingoInputValue(doc, ['_xq']);
      if (!semesterName) {
        try {
          const sel = doc.querySelector('select[name*="xnxq"], select#xnxq, select#sel_xnxq, select');
          if (sel) {
            const parsed = parseSemesterFromSelect(sel);
            if (!xn && parsed.xn) xn = parsed.xn;
            if (xq === '' && parsed.xq) xq = parsed.xq;
            const opt = sel.options && sel.options[sel.selectedIndex >= 0 ? sel.selectedIndex : 0];
            const txt = opt && String(opt.textContent || opt.text || '').trim();
            const norm = normalizeSemesterName(txt);
            if (/\d{4}-\d{4}学年第[一二]学期/.test(norm)) semesterName = norm;
          }
        } catch (_) {}
      }
      if (!semesterName) {
        const fromDoc = semesterNameFromDoc(doc);
        if (fromDoc) semesterName = fromDoc;
      }
    }

    if (xq === '' && xqLabel) {
      if (/第一|一/.test(xqLabel)) xq = '0';
      else if (/第二|二/.test(xqLabel)) xq = '1';
    }
    if (!semesterName && xn && xq !== '') {
      semesterName = buildSemesterName(xn, xq);
    }
    if (!semesterName && xn && xn1 && xqLabel) {
      const norm = normalizeSemesterName(`${xn}-${xn1}学年${xqLabel}`);
      if (/\d{4}-\d{4}学年第[一二]学期/.test(norm)) semesterName = norm;
    }
    if (!semesterName && fallbackSemesterName) {
      semesterName = normalizeSemesterName(fallbackSemesterName);
    }

    if (!xh || !xn || xq === '') return null;
    const raw = `xn=${xn}&xq=${xq}&xh=${xh}`;
    let b64 = '';
    try {
      b64 = typeof btoa === 'function' ? btoa(raw) : '';
    } catch (_) {
      b64 = '';
    }
    if (!b64) return null;
    return { xh, xn, xq, b64, semesterName };
  }

  /*
   * 同步元数据：学期 / 当前周 / 总周数 / 第1周周一 / 当前校区作息表。
   * 学期和教学周以教务页面实际读到的值为准；页面没渲染出来时才使用 config 兜底。
   * 总周数只接受 1..25 的合理值（教务旧页面偶发 30 周选项并不属于正式校历）。
   */
  function resolveSyncMetadata(params, calendar, config) {
    const cf = (config && config.semesterFallback) || {};
    const fromParams = params && params.semesterName ? normalizeSemesterName(params.semesterName) : '';
    const fromCal = calendar && calendar.semesterName ? normalizeSemesterName(calendar.semesterName) : '';
    let semesterName = '';
    if (/\d{4}-\d{4}学年第[一二]学期/.test(fromParams)) semesterName = fromParams;
    else if (/\d{4}-\d{4}学年第[一二]学期/.test(fromCal)) semesterName = fromCal;
    else if (params && params.xn && params.xq !== '') semesterName = buildSemesterName(params.xn, params.xq);
    if (!semesterName) semesterName = normalizeSemesterName(cf.name || '') || null;

    let totalWeeks = 0;
    const calWeeks = parseInt(calendar && calendar.totalWeeks, 10);
    if (!isNaN(calWeeks) && calWeeks >= 1 && calWeeks <= 25) totalWeeks = calWeeks;
    if (!totalWeeks) {
      const fallbackWeeks = parseInt(cf.totalWeeks, 10);
      totalWeeks = !isNaN(fallbackWeeks) && fallbackWeeks >= 1 && fallbackWeeks <= 30 ? fallbackWeeks : 20;
    }

    const rawWeek = parseInt(calendar && calendar.currentWeek, 10);
    const currentWeek = !isNaN(rawWeek) && rawWeek >= 1 && rawWeek <= totalWeeks ? rawWeek : null;

    let startMonday = (calendar && calendar.startMonday) || cf.startMonday || '';
    if (!/^\d{4}-\d{2}-\d{2}$/.test(String(startMonday))) startMonday = '';
    if (!startMonday && calendar && calendar.mondayMonthDay && currentWeek) {
      const computed = computeSemesterStartMonday(currentWeek, calendar.mondayMonthDay);
      if (computed) startMonday = computed;
    }

    let bellSchedule = [];
    const rawBell = config && Array.isArray(config.bellSchedule) ? config.bellSchedule : [];
    bellSchedule = rawBell
      .map((b) => {
        if (!b) return null;
        const period = parseInt(b.period, 10);
        if (isNaN(period)) return null;
        return {
          period,
          label: String(b.label || `第${period}节`),
          section: String(b.section || ''),
          start: String(b.start || ''),
          end: String(b.end || ''),
        };
      })
      .filter(Boolean);

    return {
      semesterName: semesterName || null,
      semesterStartMonday: startMonday || null,
      totalWeeks,
      currentWeek,
      bellSchedule,
    };
  }

  function getWebVpnPrefix(win) {
    try {
      const pathname = String((win && win.location && win.location.pathname) || '');
      const m = pathname.match(/^(\/https\/[^/]+)\//);
      if (m) return m[1];
    } catch (_) {}
    return '';
  }

  function startKingoListFetch(params, fetchWin, stateWin) {
    const host = stateWin || window;
    const state = {
      key: `${params.xn}|${params.xq}|${params.xh}`,
      status: 'loading',
      startedAt: Date.now(),
      html: '',
      error: '',
    };
    host.__GDBTU_KB_LIST_FETCH__ = state;

    (async () => {
      try {
        const prefix = getWebVpnPrefix(fetchWin) || getWebVpnPrefix(window);
        const url =
          `${prefix}/wsxk/xkjg.ckdgxsxdkchj_data10319.jsp?params=` +
          encodeURIComponent(params.b64);
        const doFetch =
          fetchWin && typeof fetchWin.fetch === 'function'
            ? fetchWin.fetch.bind(fetchWin)
            : window.fetch.bind(window);
        let timer = null;
        const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
        if (controller) timer = setTimeout(() => { try { controller.abort(); } catch (_) {} }, 15000);
        let resp;
        try {
          resp = await doFetch(url, {
            method: 'GET',
            credentials: 'include',
            cache: 'no-store',
            headers: { Accept: 'text/html,application/xhtml+xml,*/*;q=0.8' },
            signal: controller ? controller.signal : undefined,
          });
        } finally {
          if (timer) clearTimeout(timer);
        }
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
        const clone = typeof resp.clone === 'function' ? resp.clone() : null;
        const buf = await resp.arrayBuffer();
        let html = '';
        try {
          html = new TextDecoder('gbk').decode(buf);
        } catch (_) {
          try {
            html = new TextDecoder('gb18030').decode(buf);
          } catch (__) {
            if (clone) {
              try { html = await clone.text(); } catch (___) {}
            }
            if (!html && typeof TextDecoder !== 'undefined') {
              html = new TextDecoder('utf-8').decode(buf);
            }
          }
        }
        state.html = html || '';
        state.status = 'done';
      } catch (e) {
        state.error = String((e && e.message) || e || 'fetch failed');
        state.status = 'error';
      }
    })();

    return state;
  }

  function finishTimetableResult(courses, unslottedCourses, semesterName, syncMode, urls, metadata) {
    const meta = metadata || {};
    const finalSemesterName = meta.semesterName || semesterName || null;
    const mergedMeta = Object.assign({}, meta, { semesterName: finalSemesterName });
    if (syncMode === 'all') {
      saveAllTimetable(Object.assign({ courses, unslottedCourses }, mergedMeta));
      return Object.assign(
        { stage: 'EXAM_NAVIGATE', url: getExamUrl(urls) },
        mergedMeta
      );
    }
    return Object.assign(
      {
        stage: 'DONE',
        courses,
        unslottedCourses,
      },
      mergedMeta
    );
  }

  /**
   * Reuse the logged-in WebView session to fetch the list-view timetable
   * endpoint directly (same-origin fetch -> GBK decode -> parse).
   * Returns null if the page has not exposed 学号/学年/学期 yet.
   */
  function probeKingoListImport(opts) {
    const {
      frame1Doc,
      reportDoc,
      fetchWin,
      semesterName,
      syncMode,
      urls,
      calendar,
      config,
    } = opts;
    const params = extractKingoListRequestParams(frame1Doc, reportDoc, semesterName);
    if (!params) return null;
    const metadata = resolveSyncMetadata(
      params,
      calendar || (typeof window !== 'undefined' ? window.__GDBTU_CALENDAR__ : null),
      config
    );

    const stateWin = window;
    const key = `${params.xn}|${params.xq}|${params.xh}`;
    let state = stateWin.__GDBTU_KB_LIST_FETCH__;
    if (!state || state.key !== key) {
      state = startKingoListFetch(params, fetchWin || window, stateWin);
    }

    if (state.status === 'loading') {
      return { pending: true };
    }
    if (state.status === 'done') {
      const parsed = parseKingoListHtml(state.html);
      if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
        return {
          result: finishTimetableResult(
            parsed.courses,
            parsed.unslottedCourses,
            metadata.semesterName || semesterName || params.semesterName || null,
            syncMode,
            urls,
            metadata
          ),
        };
      }
      if (/统一身份认证|caslogin|用户登录|请登录|login/i.test(state.html || '')) {
        return { expired: true };
      }
      return { failed: '列表接口未返回课程表格' };
    }
    return { failed: state.error || '列表接口请求失败' };
  }

  /**
   * Compute Semester Week 1 Monday (YYYY-MM-DD) from current teaching week `currentWeek`
   * and current week's Monday `MM-DD` label (e.g., "11-30") using closest year to `referenceDate`.
   */
  function computeSemesterStartMonday(currentWeek, mondayMonthDay, referenceDate) {
    const wk = parseInt(currentWeek, 10);
    if (isNaN(wk) || wk < 1 || wk > 30) return null;
    const mdMatch = String(mondayMonthDay || '').match(/(\d{1,2})-(\d{1,2})/);
    if (!mdMatch) return null;

    const month = parseInt(mdMatch[1], 10);
    const day = parseInt(mdMatch[2], 10);
    const ref = referenceDate ? new Date(referenceDate) : new Date();
    const refYear = ref.getFullYear();

    // Choose year in [refYear-1, refYear, refYear+1] closest to ref date
    let bestDate = null;
    let bestDiff = Infinity;
    for (const y of [refYear - 1, refYear, refYear + 1]) {
      const candidate = new Date(Date.UTC(y, month - 1, day));
      const diff = Math.abs(candidate.getTime() - ref.getTime());
      if (diff < bestDiff) {
        bestDiff = diff;
        bestDate = candidate;
      }
    }
    if (!bestDate) return null;

    const startMs = bestDate.getTime() - (wk - 1) * 7 * 86400 * 1000;
    const startDate = new Date(startMs);
    const yyyy = startDate.getUTCFullYear();
    const mm = String(startDate.getUTCMonth() + 1).padStart(2, '0');
    const dd = String(startDate.getUTCDate()).padStart(2, '0');
    return `${yyyy}-${mm}-${dd}`;
  }

  function collectAccessibleDocuments(rootDoc, maxDepth = 3) {
    const docs = [];
    const seen = new Set();
    function visit(d, depth) {
      if (!d || depth > maxDepth || seen.has(d)) return;
      seen.add(d);
      docs.push(d);
      let frames = [];
      try {
        frames = Array.from(d.querySelectorAll('iframe, frame'));
      } catch (_) {}
      for (const f of frames) {
        try {
          if (f && f.contentDocument) visit(f.contentDocument, depth + 1);
        } catch (_) {}
      }
    }
    visit(rootDoc, 0);
    return docs;
  }

  /**
   * Extract calendar metadata from the PC portal:
   *   - currentWeek / totalWeeks / mondayMonthDay from #jxz (current teaching week select)
   *   - semesterName from #yearterm / semester select / page text
   * Scans same-origin frames (#frmDesk -> homepage.jsp) as well as top document.
   */
  function extractCalendarFromHomesDocument(doc, referenceDate) {
    if (!doc) return null;
    try {
      const result = {
        currentWeek: null,
        totalWeeks: null,
        startMonday: null,
        semesterName: null,
        mondayMonthDay: null,
      };

      const docsToSearch = collectAccessibleDocuments(doc, 3);
      for (const d of docsToSearch) {
        if (!d) continue;

        if (!result.semesterName) {
          const fromDoc = semesterNameFromDoc(d);
          if (fromDoc) result.semesterName = fromDoc;
        }

        let sel = null;
        try {
          sel = d.getElementById ? d.getElementById('jxz') : null;
        } catch (_) {}
        if (!sel) {
          try {
            sel = d.querySelector ? d.querySelector('select#jxz, select[name="jxz"]') : null;
          } catch (_) {}
        }

        if (sel) {
          if (result.currentWeek == null) {
            let weekVal = parseInt(sel.value, 10);
            if (isNaN(weekVal) && sel.selectedIndex >= 0 && sel.options && sel.options[sel.selectedIndex]) {
              const m = String(sel.options[sel.selectedIndex].textContent || '').match(/(\d{1,2})/);
              if (m) weekVal = parseInt(m[1], 10);
            }
            if (!isNaN(weekVal) && weekVal >= 1 && weekVal <= 30) result.currentWeek = weekVal;
          }
          if (result.totalWeeks == null) {
            let options = [];
            try {
              options = sel.options ? Array.from(sel.options) : Array.from(sel.querySelectorAll('option'));
            } catch (_) {}
            let maxVal = 0;
            for (const o of options) {
              const v = parseInt(o && o.value, 10);
              if (!isNaN(v) && v > maxVal) maxVal = v;
            }
            // 只接受合理学期周数；旧页面偶发的 30 周选项不作为正式周数。
            if (maxVal >= 1 && maxVal <= 25) result.totalWeeks = maxVal;
          }
        }

        const bodyText = d.body ? String(d.body.textContent || '') : '';
        if (!result.semesterName && bodyText) {
          const semMatch = bodyText.match(/(\d{4}\s*[-–—~～至]\s*\d{4}\s*学年\s*第?\s*[一二12]\s*学期)/);
          if (semMatch) {
            const norm = normalizeSemesterName(semMatch[1]);
            if (/\d{4}-\d{4}学年第[一二]学期/.test(norm)) result.semesterName = norm;
          }
        }

        if (!result.mondayMonthDay && bodyText) {
          const monMatch = bodyText.match(/一\s*(\d{1,2})\s*[-月]\s*(\d{1,2})/);
          if (monMatch) {
            const mm = parseInt(monMatch[1], 10);
            const dd = parseInt(monMatch[2], 10);
            if (mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31) {
              result.mondayMonthDay = `${mm}-${dd}`;
            }
          }
        }
      }

      if (result.currentWeek != null && result.mondayMonthDay) {
        result.startMonday = computeSemesterStartMonday(
          result.currentWeek,
          result.mondayMonthDay,
          referenceDate
        );
      }

      const foundAny =
        result.currentWeek != null ||
        result.totalWeeks != null ||
        !!result.startMonday ||
        !!result.semesterName ||
        !!result.mondayMonthDay;
      return foundAny ? result : null;
    } catch (_) {
      // Cross-origin or iframe still loading
    }
    return null;
  }

  function mergeCalendarMetadata(prev, next) {
    const out = Object.assign({}, prev || {});
    if (next) {
      for (const key of ['currentWeek', 'totalWeeks', 'startMonday', 'semesterName', 'mondayMonthDay']) {
        if (next[key] != null && next[key] !== '' && !out[key]) out[key] = next[key];
      }
    }
    return out;
  }

  /**
   * High-level WebView state probe called repeatedly by Flutter during sync.
   * Returns a JSON-serializable state object describing current progress.
   *
   * Version 2026.12.06.2: Stays inside `homes.action` and clicks the native
   * `教学安排` (S203) menu item so Kingo's Referer/frame check always passes,
   * then reads `#frmDesk -> #frame_1 -> #frmReport` in-place.
   */
  function findNestedReportDocument(rootDoc) {
    try {
      const frmDesk = rootDoc.getElementById('frmDesk');
      const deskDoc = frmDesk && frmDesk.contentDocument;
      if (!deskDoc) return { semesterName: null, reportDoc: null, frame1Doc: null };

      const frame1 = deskDoc.getElementById('frame_1');
      const frame1Doc = frame1 && frame1.contentDocument;
      const frame1Win = frame1 && frame1.contentWindow;
      if (!frame1Doc) return { semesterName: null, reportDoc: null, frame1Doc: null, frame1Win: null };

      let semesterName = semesterNameFromDoc(frame1Doc) || null;
      if (!semesterName) {
        const semSel = frame1Doc.querySelector(
          'select[name*="xnxq"], select#sel_xnxq, select'
        );
        if (semSel && semSel.selectedOptions && semSel.selectedOptions[0]) {
          const norm = normalizeSemesterName(semSel.selectedOptions[0].textContent.trim());
          if (norm.includes('学年')) semesterName = norm;
        }
      }

      const frmReport = frame1Doc.getElementById('frmReport');
      const reportDoc = frmReport && frmReport.contentDocument;
      return { semesterName, reportDoc, frame1Doc, frame1Win };
    } catch (_) {
      return { semesterName: null, reportDoc: null, frame1Doc: null, frame1Win: null };
    }
  }

  function fireMenuDomClick(el) {
    if (!el) return false;
    try {
      const doc = el.ownerDocument || document;
      const win = doc.defaultView || window;
      const evOpts = { bubbles: true, cancelable: true, view: win };
      try { el.dispatchEvent(new win.MouseEvent('mousedown', evOpts)); } catch (_) {}
      try { el.dispatchEvent(new win.MouseEvent('mouseup', evOpts)); } catch (_) {}
      if (typeof el.click === 'function') el.click();
      else el.dispatchEvent(new win.MouseEvent('click', evOpts));
      return true;
    } catch (_) {
      return false;
    }
  }

  function pickMenuClickTarget(el) {
    if (!el) return null;
    try {
      if (el.matches && el.matches('a, button')) return el;
      const inner = el.querySelector && el.querySelector('a, button');
      if (inner) return inner;
    } catch (_) {}
    return el;
  }

  function clickTeachingArrangementMenu(rootDoc) {
    try {
      const docs = collectAccessibleDocuments(rootDoc, 2);
      const uniqueDocs = docs.length ? docs : [rootDoc];

      // 1) 精准命中教务 S203 菜单 / 个人课表入口。优先点内部 <a>/<button>，
      //    否则部分青果页面点外层 <li> 只会触发父菜单展开，不会真正跳转。
      for (const doc of uniqueDocs) {
        if (!doc || !doc.querySelector) continue;
        const direct =
          doc.querySelector('#accordion li.menu-item[data-code="S203"]') ||
          doc.querySelector('li.menu-item[data-code="S203"]') ||
          doc.querySelector('li[data-code="S203"]') ||
          doc.querySelector('[data-code="S203"]') ||
          doc.querySelector('li.menu-item[title="个人课表"]') ||
          doc.querySelector('a[title="个人课表"]') ||
          doc.querySelector('li.menu-item[title="教学安排"]');
        if (direct && fireMenuDomClick(pickMenuClickTarget(direct))) return true;
      }

      // 2) onclick / href 中带 S203 或 xkjg.wdkb 的入口
      for (const doc of uniqueDocs) {
        if (!doc || !doc.querySelector) continue;
        const coded =
          doc.querySelector('[onclick*="S203"], [onclick*="xkjg.wdkb"]') ||
          doc.querySelector('[href*="xkjg.wdkb"]');
        if (coded && fireMenuDomClick(pickMenuClickTarget(coded))) return true;
      }

      // 3) 按可见文案查找：优先「个人课表」，找不到再点「教学安排」父菜单展开
      for (const doc of uniqueDocs) {
        if (!doc || !doc.querySelectorAll) continue;
        const items = Array.from(doc.querySelectorAll('li.menu-item, li, a, button'));
        const cleanText = (el) =>
          String((el && el.textContent) || '').replace(/\s+/g, '').trim();
        let target = items.find((el) => cleanText(el) === '个人课表');
        if (!target) {
          target = items.find((el) => {
            const t = cleanText(el);
            return t.includes('个人课表') && t.length <= 12;
          });
        }
        if (!target) target = items.find((el) => cleanText(el) === '教学安排');
        if (!target) {
          target = items.find((el) => {
            const t = cleanText(el);
            return t.includes('教学安排') && t.length <= 16;
          });
        }
        if (target && fireMenuDomClick(pickMenuClickTarget(target))) return true;
      }
    } catch (_) {
      // Ignore click errors while DOM is settling
    }
    return false;
  }

  function getExamUrl(urls) {
    if (urls && urls.pcExamUrl) return urls.pcExamUrl;
    const prefix = (urls && urls.pcOriginPrefix) || '';
    return prefix
      ? `${prefix.replace(/\/+$/, '')}/student/ksap.ksapb.html?menucode=S20403&bqflag=1`
      : '';
  }

  function getTimetableFallbackUrl(urls) {
    if (urls && urls.pcTimetableUrl) return urls.pcTimetableUrl;
    const prefix = (urls && urls.pcOriginPrefix) || '';
    return prefix
      ? `${prefix.replace(/\/+$/, '')}/student/xkjg.wdkb.jsp?menucode=S20301`
      : '';
  }

  function saveAllTimetable(obj) {
    try { window.__GDBTU_ALL_TIMETABLE__ = obj; } catch (_) {}
    try { sessionStorage.setItem('__GDBTU_ALL_TIMETABLE_SAVED__', JSON.stringify(obj)); } catch (_) {}
  }

  function loadSavedTimetable() {
    try {
      const raw = sessionStorage.getItem('__GDBTU_ALL_TIMETABLE_SAVED__');
      if (!raw) return null;
      const obj = JSON.parse(raw);
      return obj && obj.courses ? obj : null;
    } catch (_) { return null; }
  }

  function attachSavedCourses(res, saved) {
    if (!res || !saved) return res;
    res.courses = saved.courses || [];
    res.unslottedCourses = saved.unslottedCourses || [];
    for (const key of ['semesterName', 'semesterStartMonday', 'totalWeeks', 'currentWeek', 'bellSchedule']) {
      if (res[key] == null && saved[key] != null) res[key] = saved[key];
    }
    return res;
  }

  function pad2(n) {
    return String(n).padStart(2, '0');
  }

  /**
   * Parse Kingo exam time text such as:
   *   "2026-09-19(3周 星期六)14:30-16:10"
   *   "2026-01-09(19周 星期五)08:00-09:40"
   * 年份、月、日、时间都直接按教务表格「考试时间」里的原文读取；
   * 不再用学年学期改写年份。
   */
  function parseExamTime(rawTime) {
    const text = String(rawTime || '').replace(/\s+/g, ' ').trim();
    if (!text) {
      return {
        rawTime: '',
        date: '',
        weekText: '',
        weekdayText: '',
        startTime: '',
        endTime: '',
      };
    }

    let year = 0;
    let month = 0;
    let day = 0;

    const dated = text.match(/(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?/);
    if (dated) {
      year = parseInt(dated[1], 10);
      month = parseInt(dated[2], 10);
      day = parseInt(dated[3], 10);
    } else {
      // 无年份的月日写法：09-19 / 9-19 / 9月19日（位于单元格开头）
      const head = text.replace(/^[\s\u3000\[【]+/, '');
      const monthDay = head.match(/^(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?(?=$|[^\d])/);
      if (monthDay) {
        month = parseInt(monthDay[1], 10);
        day = parseInt(monthDay[2], 10);
      }
    }

    if (month < 1 || month > 12 || day < 1 || day > 31) {
      month = 0;
      day = 0;
    }

    let weekText = '';
    let weekdayText = '';
    const paren = text.match(/[（(]\s*([^（）()]*?)\s*[）)]/);
    if (paren) {
      const parts = paren[1].trim().split(/\s+/).filter(Boolean);
      if (parts.length > 0) {
        if (/^(周|星期)/.test(parts[0])) {
          weekdayText = parts[0];
          weekText = parts.slice(1).join(' ');
        } else {
          weekText = parts[0];
          weekdayText = parts.slice(1).join(' ');
        }
      }
    }

    let startTime = '';
    let endTime = '';
    const range = text.match(
      /(\d{1,2})[:：](\d{2})\s*[-~～至—–到]+\s*(\d{1,2})[:：](\d{2})/
    );
    if (range) {
      startTime = `${pad2(range[1])}:${range[2]}`;
      endTime = `${pad2(range[3])}:${range[4]}`;
    } else {
      const single = text.match(/(\d{1,2})[:：](\d{2})/);
      if (single) startTime = `${pad2(single[1])}:${single[2]}`;
    }

    let date = '';
    if (month > 0 && day > 0) {
      let resolvedYear = year;
      if (!resolvedYear) {
        // 仅在原文没有年份（如 09-19 / 9月19日）时，按当前日期就近补全。
        const now = new Date();
        const curYear = now.getFullYear();
        const curMonth = now.getMonth() + 1;
        resolvedYear = month >= 8
          ? (curMonth >= 8 ? curYear : curYear - 1)
          : (curMonth >= 8 ? curYear + 1 : curYear);
      }
      date = `${resolvedYear}-${pad2(month)}-${pad2(day)}`;
    }

    return {
      rawTime: text,
      date,
      weekText,
      weekdayText,
      startTime,
      endTime,
    };
  }

  function parseExamLocation(rawLocation) {
    const text = String(rawLocation || '').replace(/\s+/g, ' ').trim();
    if (!text) {
      return { location: '', campus: '', room: '' };
    }
    const tokens = text.split(' ').filter(Boolean);
    const campus = tokens.length > 1 && tokens[0].endsWith('校区') ? tokens[0] : '';
    const room = tokens.length > 1 ? tokens[tokens.length - 1] : text;
    return { location: text, campus, room };
  }

  /**
   * Parse Kingo exam schedule report document (`ksap.ksapb_date.jsp`).
   * Dynamically locates columns by header text rather than hardcoded indices.
   */
  function parseKingoExamDocument(doc, meta) {
    const info = meta || {};
    let semesterName = (info.semesterName || '').trim();
    let roundName = (info.roundName || '').trim();
    const semesterCode = (info.semesterCode || '').trim();
    const roundCode = (info.roundCode || '').trim();

    try {
      const bodyText = doc && doc.body ? doc.body.textContent || '' : '';
      if (!semesterName && doc && doc.querySelector) {
        const titleSub = doc.querySelector('.title div');
        if (titleSub) semesterName = (titleSub.textContent || '').trim();
      }
      if (!roundName && bodyText) {
        const roundMatch = bodyText.match(/考试轮次[:：]\s*([^\r\n]+)/);
        if (roundMatch) {
          roundName = roundMatch[1].replace(/考试人[:：].*$/, '').trim();
        }
      }
      if (bodyText.includes('没有检索到记录')) {
        return {
          exams: [],
          isEmpty: true,
          foundTable: true,
          semesterCode,
          semesterName,
          roundCode,
          roundName,
        };
      }
    } catch (_) {
      // Ignore optional metadata lookup errors
    }

    const tables = doc ? Array.from(doc.querySelectorAll('table')) : [];
    let examTable = null;
    let colIdx = null;

    for (const tbl of tables) {
      const rows = Array.from(tbl.querySelectorAll('tr'));
      for (const row of rows) {
        const cells = Array.from(row.querySelectorAll('td, th')).map((c) =>
          (c.textContent || '').replace(/\s+/g, '').trim()
        );
        const courseIdx = cells.findIndex((h) => h === '课程' || h.includes('课程'));
        const timeIdx = cells.findIndex((h) => h.includes('考试时间'));
        if (courseIdx !== -1 && timeIdx !== -1) {
          examTable = tbl;
          colIdx = {
            course: courseIdx,
            credits: cells.findIndex((h) => h.includes('学分')),
            time: timeIdx,
            location: cells.findIndex((h) => h.includes('考试地点') || h.includes('地点')),
            seat: cells.findIndex((h) => h.includes('座位')),
          };
          break;
        }
      }
      if (examTable) break;
    }

    if (!examTable || !colIdx) {
      // 没找到考试表 != 没有考试：登录失效/错误页也长这样，
      // 必须让上层计为检索失败，否则假空结果会清空已同步考试。
      return {
        exams: [],
        isEmpty: true,
        foundTable: false,
        semesterCode,
        semesterName,
        roundCode,
        roundName,
      };
    }

    const exams = [];
    const seen = new Set();
    const tbody = examTable.querySelector && examTable.querySelector('tbody');
    const dataRows = tbody
      ? Array.from(tbody.querySelectorAll('tr'))
      : Array.from(examTable.querySelectorAll('tr'));

    for (const row of dataRows) {
      const cells = Array.from(row.querySelectorAll('td')).map((c) =>
        (c.textContent || '').replace(/\s+/g, ' ').trim()
      );
      if (cells.length <= Math.max(colIdx.course, colIdx.time)) continue;

      const rawCourse = cells[colIdx.course] || '';
      if (!rawCourse || rawCourse === '课程') continue;

      const codeMatch = rawCourse.match(/^\[([^\]]+)\](.*)$/);
      const courseCode = codeMatch ? codeMatch[1].trim() : '';
      const courseName = (codeMatch ? codeMatch[2] : rawCourse).trim();
      if (!courseName) continue;

      const credits = colIdx.credits >= 0 ? (cells[colIdx.credits] || '') : '';
      const rawTime = colIdx.time >= 0 ? (cells[colIdx.time] || '') : '';
      const rawLoc = colIdx.location >= 0 ? (cells[colIdx.location] || '') : '';
      const seatNo = colIdx.seat >= 0 ? (cells[colIdx.seat] || '') : '';

      const timeInfo = parseExamTime(rawTime);
      const locInfo = parseExamLocation(rawLoc);
      const id = [
        semesterCode,
        roundCode,
        courseCode || courseName,
        timeInfo.date,
        timeInfo.startTime,
      ].join('|');

      if (seen.has(id)) continue;
      seen.add(id);

      exams.push({
        id,
        semesterCode,
        semesterName,
        roundCode,
        roundName,
        courseCode,
        courseName,
        credits,
        rawTime: timeInfo.rawTime,
        date: timeInfo.date,
        weekText: timeInfo.weekText,
        weekdayText: timeInfo.weekdayText,
        startTime: timeInfo.startTime,
        endTime: timeInfo.endTime,
        location: locInfo.location,
        campus: locInfo.campus,
        room: locInfo.room,
        seatNo,
      });
    }

    return {
      exams,
      isEmpty: exams.length === 0,
      foundTable: true,
      semesterCode,
      semesterName,
      roundCode,
      roundName,
    };
  }

  function delayMs(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  function submitExamReportAndWait(doc, frmReport, btnQry, actionForm) {
    return new Promise((resolve) => {
      let settled = false;
      const done = () => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (frmReport && frmReport.removeEventListener) {
          frmReport.removeEventListener('load', onLoad);
        }
        resolve();
      };
      const onLoad = () => setTimeout(done, 50);
      const timer = setTimeout(done, 4500);
      if (frmReport && frmReport.addEventListener) {
        frmReport.addEventListener('load', onLoad);
      }
      try {
        if (btnQry && typeof btnQry.click === 'function') {
          btnQry.click();
        } else if (actionForm) {
          actionForm.action = 'ksap.ksapb_date.jsp';
          actionForm.target = 'frmReport';
          actionForm.method = 'post';
          actionForm.submit();
        } else {
          done();
        }
      } catch (_) {
        done();
      }
    });
  }

  function decodeExamHtmlBuffer(buf, contentType) {
    const ct = String(contentType || '').toLowerCase();
    const enc = ct.includes('utf-8') || ct.includes('utf8') ? 'utf-8' : 'gb18030';
    try {
      return new TextDecoder(enc).decode(buf);
    } catch (_) {
      try {
        return new TextDecoder('gbk').decode(buf);
      } catch (__) {
        return new TextDecoder('utf-8').decode(buf);
      }
    }
  }

  async function fetchExamRoundParsed(doc, win, actionForm, meta) {
    if (typeof win.fetch !== 'function' || typeof win.DOMParser !== 'function') {
      return null;
    }
    const baseHref = (doc && doc.baseURI) || (win.location && win.location.href) || '';
    const postUrl = new win.URL('ksap.ksapb_date.jsp', baseHref).href;
    const params = new win.URLSearchParams();
    if (actionForm && typeof win.FormData === 'function') {
      const fd = new win.FormData(actionForm);
      fd.forEach((v, k) => params.set(k, String(v)));
    }
    params.set('xnxq', meta.semesterCode);
    params.set('kslc', meta.roundCode);

    const ctrl = typeof win.AbortController === 'function' ? new win.AbortController() : null;
    const timer = ctrl ? setTimeout(() => ctrl.abort(), 4500) : null;
    try {
      const res = await win.fetch(postUrl, {
        method: 'POST',
        credentials: 'include',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
        body: params.toString(),
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (!res.ok) return null;
      const buf = await res.arrayBuffer();
      const html = decodeExamHtmlBuffer(buf, res.headers && res.headers.get('content-type'));
      if (
        !html ||
        (!html.includes('没有检索到记录') &&
          !html.includes('考试时间') &&
          !html.includes('广东工商'))
      ) {
        return null;
      }
      const parsedDoc = new win.DOMParser().parseFromString(html, 'text/html');
      const parsed = parseKingoExamDocument(parsedDoc, meta);
      // 页面里没有考试表（多半是登录失效/错误页）不算检索成功。
      return parsed && parsed.foundTable ? parsed : null;
    } catch (_) {
      return null;
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  function getCleanSelectOptions(sel) {
    try {
      return Array.from((sel && sel.options) || [])
        .filter((o) => String(o.value || '').trim().length > 0)
        .map((o) => ({
          code: String(o.value).trim(),
          name: String(o.textContent || o.value).replace(/\s+/g, ' ').trim(),
        }))
        .filter((o) => o.code && !/^(请选择|全部|所有)$/.test(o.name));
    } catch (_) { return []; }
  }

  function hasUsableSemesterOptions(sel) {
    try {
      return Array.from((sel && sel.options) || []).some((o) => {
        const v = String(o.value || '').trim();
        const t = String(o.textContent || '').trim();
        return Boolean(v && t && !/^(请选择|全部|所有)$/.test(t));
      });
    } catch (_) { return false; }
  }

  function setSelectValueAndNotify(sel, win, value) {
    if (!sel) return false;
    try {
      const proto = win && win.HTMLSelectElement && win.HTMLSelectElement.prototype;
      const setter = proto && Object.getOwnPropertyDescriptor(proto, 'value') &&
        Object.getOwnPropertyDescriptor(proto, 'value').set;
      if (setter) setter.call(sel, value); else sel.value = value;
    } catch (_) { try { sel.value = value; } catch (__) { return false; } }
    try { sel.dispatchEvent(new (win.Event)('input', { bubbles: true })); } catch (_) {}
    try { sel.dispatchEvent(new (win.Event)('change', { bubbles: true })); } catch (_) {}
    try { if (typeof sel.blur === 'function') sel.blur(); } catch (_) {}
    return true;
  }

  function startExamScrapeTask(doc, targetWin, stateWin) {
    const win = targetWin || window;
    const hostWin = stateWin || win;
    if (hostWin.__GDBTU_EXAM_TASK_STARTED__) return;
    hostWin.__GDBTU_EXAM_TASK_STARTED__ = true;
    hostWin.__GDBTU_EXAM_PROGRESS__ = { message: '正在等待考试查询页加载...' };

    (async () => {
      const origAlert = win.alert;
      const allExams = [];
      const seenExamIds = new Set();
      let semesters = [];
      let chosenSemesterName = '';
      let timetableSemesterName = '';
      let roundsFound = 0;
      let queriedRounds = 0;
      let failedRounds = 0;
      let roundErrors = [];

      try {
        win.alert = function (msg) {
          hostWin.__GDBTU_LAST_EXAM_ALERT__ = String(msg || '');
        };

        const xnxqSel = doc.getElementById('xnxq');
        const kslcSel = doc.getElementById('kslc');
        const frmReport = doc.getElementById('frmReport');
        const btnQry = doc.getElementById('btnQry');
        const actionForm = doc.getElementById('ActionForm');

        if (!xnxqSel || !kslcSel || !frmReport) {
          throw new Error('考试查询表单元素缺失（xnxq/kslc/frmReport）');
        }

        const deadlineAt = Date.now() + 240000;

        // 1) 等「学年学期」下拉真正加载出可选学期（排除“请选择”占位）。
        let semWaitStart = Date.now();
        while (!hasUsableSemesterOptions(xnxqSel) && Date.now() - semWaitStart < 15000 && Date.now() < deadlineAt) {
          if (Date.now() - semWaitStart > 1500 && typeof win.cGrade === 'function') {
            try { win.cGrade(); } catch (_) {}
          }
          await delayMs(150);
        }
        const allSemesters = getCleanSelectOptions(xnxqSel)
          .filter((o) => /学年|学期|\d{4}/.test(o.name) || /^\d{4}/.test(o.code))
          .sort((a, b) => b.code.localeCompare(a.code));
        if (allSemesters.length === 0) {
          const rawOpts = getCleanSelectOptions(xnxqSel).map((o) => `${o.code}=${o.name}`).join(',');
          throw new Error(`未读取到学年学期选项（当前选项：${rawOpts || '空'}）`);
        }
        const saved = loadSavedTimetable();
        timetableSemesterName = (saved && saved.semesterName) || '';
        // 读取所有学年学期的所有考试轮次（不只当前学期）。
        semesters = allSemesters;
        chosenSemesterName = timetableSemesterName || (semesters[0] && semesters[0].name) || '';

        for (let semIndex = 0; semIndex < semesters.length; semIndex++) {
          const sem = semesters[semIndex];
          if (Date.now() > deadlineAt) {
            // 未读完的学期计入失败：Dart 侧据此保留旧考试，不全量替换。
            failedRounds += 1;
            roundErrors.push(`超出总时限，未读取：${sem.name}`);
            break;
          }
          if (semIndex === 0) chosenSemesterName = sem.name;
          hostWin.__GDBTU_EXAM_PROGRESS__ = {
            semesterName: sem.name,
            message: `第 ${semIndex + 1}/${semesters.length} 个学期：${sem.name}，正在选择学年学期...`,
          };

          // 2) 选「学年学期」并触发教务联动刷新「考试轮次」。
          //    切换前先清空旧轮次，避免把上一个学期的轮次当成这一学期的结果。
          const hasChanger = typeof win.cGrade === 'function' || typeof xnxqSel.onchange === 'function';
          if (hasChanger) {
            try { kslcSel.innerHTML = '<option value="">请选择</option>'; } catch (_) {}
          }
          if (String(xnxqSel.value || '').trim() !== sem.code) {
            setSelectValueAndNotify(xnxqSel, win, sem.code);
          } else {
            // 即使页面默认已选中，也轻触一次 change，确保轮次按该学期刷新。
            try { xnxqSel.dispatchEvent(new (win.Event)('change', { bubbles: true })); } catch (_) {}
            try { if (typeof xnxqSel.onchange === 'function') xnxqSel.onchange(); } catch (_) {}
          }

          // 3) 等「考试轮次」选项出现，最多 12 秒，不提前退出。
          let rounds = [];
          const roundWaitStart = Date.now();
          let retriedCGrade = false;
          while (Date.now() - roundWaitStart < 12000 && Date.now() < deadlineAt) {
            rounds = getCleanSelectOptions(kslcSel);
            if (rounds.length > 0) break;
            if (!retriedCGrade && Date.now() - roundWaitStart > 1200) {
              retriedCGrade = true;
              if (typeof win.cGrade === 'function') {
                try { win.cGrade(); } catch (_) {}
              }
            }
            await delayMs(150);
          }
          if (rounds.length === 0) {
            const rawRounds = getCleanSelectOptions(kslcSel).map((o) => `${o.code}=${o.name}`).join(',');
            failedRounds += 1;
            roundErrors.push(`${sem.name}: 未出现考试轮次选项(${rawRounds || '空'})`);
            continue;
          }
          roundsFound += rounds.length;
          hostWin.__GDBTU_EXAM_PROGRESS__ = {
            semesterName: sem.name,
            message: `第 ${semIndex + 1}/${semesters.length} 个学期找到 ${rounds.length} 个考试轮次，正在逐个检索...`,
          };

          // 4) 逐个轮次：先真实选择轮次并点「检索」，失败再用同源 fetch 兜底。
          for (let roundIndex = 0; roundIndex < rounds.length; roundIndex++) {
            const round = rounds[roundIndex];
            if (Date.now() > deadlineAt) {
              failedRounds += 1;
              roundErrors.push(`${round.name}: 超时`);
              break;
            }
            hostWin.__GDBTU_EXAM_PROGRESS__ = {
              semesterName: sem.name,
              roundName: round.name,
              message: `学期 ${semIndex + 1}/${semesters.length} · 轮次 ${roundIndex + 1}/${rounds.length}：正在检索 ${round.name}...`,
            };
            const meta = {
              semesterCode: sem.code,
              semesterName: sem.name,
              roundCode: round.code,
              roundName: round.name,
            };
            let parsed = null;

            try {
              // 选择考试轮次
              setSelectValueAndNotify(kslcSel, win, round.code);
              await delayMs(180);
              const beforeText = (frmReport && frmReport.contentDocument && frmReport.contentDocument.body)
                ? String(frmReport.contentDocument.body.textContent || '') : '';
              // 点「检索」
              await submitExamReportAndWait(doc, frmReport, btnQry, actionForm);
              await delayMs(150);
              const reportDoc = frmReport && frmReport.contentDocument;
              const afterText = (reportDoc && reportDoc.body)
                ? String(reportDoc.body.textContent || '') : '';
              if (reportDoc && (afterText !== beforeText || afterText.includes('没有检索到记录'))) {
                const p = parseKingoExamDocument(reportDoc, meta);
                if (p && p.foundTable) parsed = p;
              }
            } catch (_) {}

            if (!parsed) {
              // fetch 兜底（同源、带登录态）
              try { parsed = await fetchExamRoundParsed(doc, win, actionForm, meta); } catch (_) {}
            }

            if (parsed) {
              queriedRounds += 1;
              for (const ex of parsed.exams || []) {
                if (!seenExamIds.has(ex.id)) {
                  seenExamIds.add(ex.id);
                  allExams.push(ex);
                }
              }
            } else {
              failedRounds += 1;
              roundErrors.push(`${round.name}: 检索失败/无响应`);
            }
          }
        }

        if (queriedRounds === 0) {
          throw new Error(
            `考试轮次均未检索成功（学期=${chosenSemesterName || '无'}，共${roundsFound}个轮次；` +
            `${roundErrors.join('；') || '无响应'}）`
          );
        }

        hostWin.__GDBTU_EXAM_RESULT__ = {
          stage: 'EXAM_DONE',
          exams: allExams,
          semesters,
          // 只回课表学期名：考试下拉最新学期可能不是课表学期，不能污染课表学期名。
          semesterName: timetableSemesterName || undefined,
          roundsFound,
          queriedRounds,
          failedRounds,
          roundErrors,
          elapsedMs: Date.now() - (hostWin.__GDBTU_EXAM_FLOW_START__ || Date.now()),
        };
      } catch (err) {
        hostWin.__GDBTU_EXAM_RESULT__ = {
          stage: 'EXAM_ERROR',
          error: String((err && err.message) || err || 'UNKNOWN'),
          exams: allExams,
          semesterName: timetableSemesterName || undefined,
          semesters,
          roundsFound,
          queriedRounds,
          failedRounds,
          roundErrors,
        };
      } finally {
        win.alert = origAlert;
      }
    })();
  }

  function clickExamArrangementMenu(rootDoc) {
    try {
      const menuItem =
        rootDoc.querySelector('#accordion li.menu-item[data-code="S204"]') ||
        rootDoc.querySelector('li.menu-item[title="课程考试"]');
      if (menuItem) {
        menuItem.click();
        return true;
      }
      const items = Array.from(rootDoc.querySelectorAll('li.menu-item, li, a'));
      const byText = items.find((el) =>
        (el.textContent || '').replace(/\s+/g, '').includes('课程考试')
      );
      if (byText) {
        byText.click();
        return true;
      }
    } catch (_) {
      // Ignore click errors while DOM is settling
    }
    return false;
  }

  function isExamFormDocReady(d) {
    if (!d) return false;
    const xnxq = d.getElementById('xnxq');
    const kslc = d.getElementById('kslc');
    return Boolean(xnxq && kslc && xnxq.options && xnxq.options.length > 0);
  }

  function findExamFrameInDesk(rootDoc) {
    try {
      // 1. Check fast hidden loader iframe directly inside homes.action first
      const fastLoader = rootDoc.getElementById('__gdbtu_exam_loader__');
      if (fastLoader) {
        try {
          const ld = fastLoader.contentDocument;
          const lHref = String((ld && ld.location && ld.location.href) || '');
          const lTitle = String((ld && ld.title) || '');
          if (lHref.includes('/cas/login') || lTitle.includes('统一身份认证')) {
            return {
              frmDesk: rootDoc.getElementById('frmDesk'),
              deskDoc: null,
              deskHref: '',
              examDoc: null,
              examWin: null,
              loaderNeedsLogin: true,
              loaderHref: lHref,
            };
          }
          if (isExamFormDocReady(ld)) {
            return {
              frmDesk: rootDoc.getElementById('frmDesk'),
              deskDoc: null,
              deskHref: lHref,
              examDoc: ld,
              examWin: fastLoader.contentWindow || window,
            };
          }
        } catch (_) {}
      }

      // 2. Fallback: inspect #frmDesk and any child iframes inside teacherstudentmenu.jsp
      const frmDesk = rootDoc.getElementById('frmDesk');
      const deskDoc = frmDesk && frmDesk.contentDocument;
      if (!deskDoc) {
        return { frmDesk: null, deskDoc: null, deskHref: '', examDoc: null, examWin: null };
      }
      let deskHref = '';
      try {
        deskHref = String((deskDoc.location && deskDoc.location.href) || '');
      } catch (_) {}

      if (isExamFormDocReady(deskDoc)) {
        return {
          frmDesk,
          deskDoc,
          deskHref,
          examDoc: deskDoc,
          examWin: frmDesk.contentWindow || window,
        };
      }

      const iframes = Array.from(deskDoc.querySelectorAll('iframe'));
      for (const fr of iframes) {
        try {
          const d = fr.contentDocument;
          if (isExamFormDocReady(d)) {
            return {
              frmDesk,
              deskDoc,
              deskHref,
              examDoc: d,
              examWin: fr.contentWindow || window,
            };
          }
        } catch (_) {}
      }
      return { frmDesk, deskDoc, deskHref, examDoc: null, examWin: null };
    } catch (_) {
      return { frmDesk: null, deskDoc: null, deskHref: '', examDoc: null, examWin: null };
    }
  }

  function runInPlaceExamStep(rootDoc, rootWin) {
    rootWin.__GDBTU_EXAM_FLOW_START__ = rootWin.__GDBTU_EXAM_FLOW_START__ || Date.now();
    const elapsedMs = () => Date.now() - rootWin.__GDBTU_EXAM_FLOW_START__;

    if (rootWin.__GDBTU_EXAM_RESULT__) {
      let res = Object.assign({}, rootWin.__GDBTU_EXAM_RESULT__);
      if (rootWin.__GDBTU_ALL_TIMETABLE__) {
        res = attachSavedCourses(res, rootWin.__GDBTU_ALL_TIMETABLE__);
        if (!res.semesterName && rootWin.__GDBTU_ALL_TIMETABLE__.semesterName) {
          res.semesterName = rootWin.__GDBTU_ALL_TIMETABLE__.semesterName;
        }
      }
      return res;
    }

    const found = findExamFrameInDesk(rootDoc);
    if (found.loaderNeedsLogin) {
      try {
        const el = rootDoc.getElementById('__gdbtu_exam_loader__');
        if (el && el.parentNode) el.parentNode.removeChild(el);
      } catch (_) {}
      return { stage: 'LOGIN_REQUIRED', href: found.loaderHref || '' };
    }

    if (found.examDoc && found.examWin) {
      startExamScrapeTask(found.examDoc, found.examWin, rootWin);
      return {
        stage: 'WAITING_EXAMS',
        progress: rootWin.__GDBTU_EXAM_PROGRESS__ || {
          message: '正在查询考试安排...',
          elapsedMs: elapsedMs(),
        },
      };
    }

    if (rootDoc.readyState === 'loading' || !rootDoc.body) {
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '等待教务框架初始化...', elapsedMs: elapsedMs() },
      };
    }

    // Fast path: mount a tiny same-origin hidden iframe directly to ksap.ksapb.html
    // so we skip homepage.jsp, S204 teacherstudentmenu.jsp, and the default S20402 tab.
    if (!rootWin.__GDBTU_EXAM_LOADER_FAILED__) {
      let loader = rootDoc.getElementById('__gdbtu_exam_loader__');
      if (!loader) {
        try {
          const directExamUrl = new rootWin.URL(
            '../student/ksap.ksapb.html?menucode=S20403&bqflag=1',
            rootWin.location.href
          ).href;
          loader = rootDoc.createElement('iframe');
          loader.id = '__gdbtu_exam_loader__';
          loader.src = directExamUrl;
          loader.style.cssText =
            'position:fixed;width:1px;height:1px;opacity:0;pointer-events:none;border:0;left:-9999px;top:-9999px;';
          rootDoc.body.appendChild(loader);
          rootWin.__GDBTU_EXAM_LOADER_AT__ = Date.now();
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '正在直连加载考试安排表...', elapsedMs: elapsedMs() },
          };
        } catch (_) {
          rootWin.__GDBTU_EXAM_LOADER_FAILED__ = true;
        }
      } else {
        const loaderElapsed = Date.now() - (rootWin.__GDBTU_EXAM_LOADER_AT__ || Date.now());
        if (loaderElapsed < 6000) {
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '正在读取考试安排表...', elapsedMs: elapsedMs() },
          };
        }
        // Fallback safety net if direct iframe timed out or was blocked
        rootWin.__GDBTU_EXAM_LOADER_FAILED__ = true;
      }
    }

    // Fallback path: wait until homes.action & homepage.jsp finish binding menu click listeners
    if (rootDoc.readyState !== 'complete') {
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '等待教务框架初始化...', elapsedMs: elapsedMs() },
      };
    }

    const stillOnHomepage =
      !found.deskHref ||
      found.deskHref.includes('homepage.jsp') ||
      found.deskHref === 'about:blank';

    // Only click S204 while #frmDesk is still on homepage.jsp (never interrupt once navigated!)
    if (stillOnHomepage) {
      const now = Date.now();
      const lastClickAt = rootWin.__GDBTU_S204_AT__ || 0;
      if (!rootWin.__GDBTU_CLICKED_S204__ || now - lastClickAt > 2500) {
        if (clickExamArrangementMenu(rootDoc)) {
          rootWin.__GDBTU_CLICKED_S204__ = true;
          rootWin.__GDBTU_S204_AT__ = now;
        }
      }
      return {
        stage: 'WAITING_EXAMS',
        progress: { message: '正在进入课程考试菜单...', elapsedMs: elapsedMs() },
      };
    }

    if (found.deskDoc && found.deskDoc.readyState === 'complete') {
      const now = Date.now();
      const lastKsapAt = rootWin.__GDBTU_KSAP_AT__ || 0;
      if (!rootWin.__GDBTU_CLICKED_KSAP__ || now - lastKsapAt > 1800) {
        const ksapLink =
          found.deskDoc.querySelector('a[title="考试安排表"]') ||
          found.deskDoc.querySelector('a[onclick*="S20403"]') ||
          Array.from(found.deskDoc.querySelectorAll('a')).find((el) =>
            (el.textContent || '').replace(/\s+/g, '').includes('考试安排表')
          );
        if (ksapLink) {
          ksapLink.click();
          rootWin.__GDBTU_CLICKED_KSAP__ = true;
          rootWin.__GDBTU_KSAP_AT__ = now;
          return {
            stage: 'WAITING_EXAMS',
            progress: { message: '已打开考试安排表，等待加载...', elapsedMs: elapsedMs() },
          };
        }
      }
    }

    return {
      stage: 'WAITING_EXAMS',
      progress: {
        message: '正在加载考试安排页...',
        deskHref: found.deskHref || '',
        readyState: rootDoc.readyState || '',
        elapsedMs: elapsedMs(),
      },
    };
  }

  function probeWebViewState(config, mode) {
    const syncMode = mode || 'timetable'; // 'timetable' | 'exam' | 'all'
    const href = String(window.location.href || '');
    const title = String(document.title || '');
    const urls = (config && config.urls) || {};

    // 1. Login page
    if (href.includes(urls.casLoginMarker || '/cas/login') || title.includes('统一身份认证')) {
      return { stage: 'LOGIN_REQUIRED', href };
    }

    // 2. WebVPN resource portal home -> redirect to PC Kingo CAS login
    if (
      href.includes('vpn.gdbtu.edu.cn') &&
      !href.includes('/https/') &&
      !href.includes('/http/')
    ) {
      return {
        stage: 'NAVIGATE',
        url: urls.pcCasLoginUrl,
        reason: 'Logged into WebVPN portal, jumping to PC Kingo CAS SSO',
      };
    }

    // 2b. Exam schedule page (`ksap.ksapb.html`) opened directly after timetable sync.
    if (href.includes(urls.pcExamMarker || 'ksap.ksapb.html')) {
      const saved = loadSavedTimetable();
      if (window.__GDBTU_EXAM_RESULT__) {
        return attachSavedCourses(Object.assign({}, window.__GDBTU_EXAM_RESULT__), saved);
      }
      const xnxqSel = document.getElementById('xnxq');
      if (!hasUsableSemesterOptions(xnxqSel)) {
        window.__GDBTU_EXAM_PAGE_TICKS__ = (window.__GDBTU_EXAM_PAGE_TICKS__ || 0) + 1;
        const pgTicks = window.__GDBTU_EXAM_PAGE_TICKS__;
        if (pgTicks === 3 || pgTicks === 8 || pgTicks === 15) {
          try { if (typeof window.cGrade === 'function') window.cGrade(); } catch (_) {}
          try { if (xnxqSel) xnxqSel.dispatchEvent(new Event('change', { bubbles: true })); } catch (_) {}
        }
        if (pgTicks >= 40) {
          const selTxt = xnxqSel && xnxqSel.options
            ? Array.from(xnxqSel.options).map((o) => `${o.value}=${(o.textContent || '').trim()}`).join(',')
            : '无 xnq 下拉框';
          const errRes = attachSavedCourses({
            stage: 'EXAM_ERROR',
            error: `考试安排页加载超时：未出现学年学期选项（${selTxt || '空'}）；页面=${String(document.title || '').slice(0, 40)}`,
            exams: [],
            semesters: [],
          }, saved);
          window.__GDBTU_EXAM_RESULT__ = errRes;
          return errRes;
        }
        return { stage: 'WAITING_EXAMS', progress: { message: '正在等待考试查询页加载学年学期...' } };
      }
      if (!window.__GDBTU_EXAM_TASK_STARTED__) {
        startExamScrapeTask(document, window, window);
      }
      return {
        stage: 'WAITING_EXAMS',
        progress: window.__GDBTU_EXAM_PROGRESS__ || { message: '正在查询考试安排...' },
      };
    }

    // 3. PC portal home (`homes.action`):
    //    Stay inside `homes.action` for BOTH timetable (S203) and exams (S204)
    //    so Kingo's Referer/frame check always passes without top-level redirect!
    if (href.includes(urls.pcHomeMarker || '/frame/homes.action')) {
      if (syncMode === 'exam') {
        return runInPlaceExamStep(document, window);
      }

      if (syncMode === 'all' && window.__GDBTU_ALL_TIMETABLE__) {
        const t = window.__GDBTU_ALL_TIMETABLE__;
        saveAllTimetable(t);
        return {
          stage: 'EXAM_NAVIGATE',
          url: getExamUrl(urls),
          semesterName: t.semesterName || null,
          semesterStartMonday: t.semesterStartMonday || null,
          totalWeeks: t.totalWeeks,
          currentWeek: t.currentWeek,
          bellSchedule: t.bellSchedule,
        };
      }

      // 每次探针都顺手读一次学期/教学周（页面可能分帧延后渲染）。
      const portalSemesterName = semesterNameFromDoc(document);
      const calNow = extractCalendarFromHomesDocument(document);
      if (calNow || portalSemesterName) {
        const merged = mergeCalendarMetadata(window.__GDBTU_CALENDAR__, calNow);
        if (portalSemesterName && !merged.semesterName) merged.semesterName = portalSemesterName;
        window.__GDBTU_CALENDAR__ = merged;
      }

      // Check if report is ALREADY loaded inside #frmDesk -> #frame_1 -> #frmReport
      const nested = findNestedReportDocument(document);
      const nestedSemesterName =
        normalizeSemesterName(
          nested.semesterName ||
          (window.__GDBTU_CALENDAR__ && window.__GDBTU_CALENDAR__.semesterName) ||
          portalSemesterName ||
          ''
        ) || null;

      // Preferred path: reuse the logged-in frame session to fetch the Kingo
      // list-view endpoint directly (same-origin fetch -> GBK -> list parser).
      if (nested.frame1Doc) {
        const listProbe = probeKingoListImport({
          frame1Doc: nested.frame1Doc,
          reportDoc: nested.reportDoc,
          fetchWin: nested.frame1Win,
          semesterName: nestedSemesterName,
          syncMode,
          urls,
          calendar: window.__GDBTU_CALENDAR__,
          config,
        });
        if (listProbe) {
          if (listProbe.result) return listProbe.result;
          if (listProbe.expired) return { stage: 'LOGIN_REQUIRED', href };
          if (listProbe.pending) return { stage: 'WAITING_REPORT', href };
        }
      }

      // 兜底：列表接口不可用时，解析已经渲染出来的个人课表二维表格。
      if (nested.reportDoc && nested.reportDoc.querySelectorAll('table').length >= 2) {
        const parsed = parseKingoReportDocument(nested.reportDoc);
        if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
          const fallbackMeta = resolveSyncMetadata(
            { semesterName: nestedSemesterName },
            window.__GDBTU_CALENDAR__,
            config
          );
          return finishTimetableResult(
            parsed.courses,
            parsed.unslottedCourses,
            fallbackMeta.semesterName || nestedSemesterName || null,
            syncMode,
            urls,
            fallbackMeta
          );
        }
      }

      if (nested.frame1Doc) {
        if (!window.__GDBTU_REPORT_SINCE__) window.__GDBTU_REPORT_SINCE__ = Date.now();
        if (
          Date.now() - window.__GDBTU_REPORT_SINCE__ > 9000 &&
          getTimetableFallbackUrl(urls) &&
          !window.__GDBTU_KB_DIRECT_NAV__
        ) {
          window.__GDBTU_KB_DIRECT_NAV__ = true;
          return { stage: 'NAVIGATE', url: getTimetableFallbackUrl(urls) };
        }
      }

      // If we haven't clicked S203 yet, first capture calendar from homepage.jsp
      if (!window.__GDBTU_CLICKED_S203__) {
        window.__GDBTU_HOME_TICKS__ = (window.__GDBTU_HOME_TICKS__ || 0) + 1;
        const rawCal = window.__GDBTU_CALENDAR__ || null;
        const hasCalendar = !!(rawCal && (
          rawCal.startMonday || rawCal.currentWeek != null || rawCal.semesterName || rawCal.totalWeeks != null
        ));
        if (hasCalendar || window.__GDBTU_HOME_TICKS__ >= 4) {
          const clicked = clickTeachingArrangementMenu(document);
          if (clicked) {
            window.__GDBTU_CLICKED_S203__ = true;
            window.__GDBTU_KB_CLICK_AT__ = Date.now();
            window.__GDBTU_KB_CLICK_TRIES__ = (window.__GDBTU_KB_CLICK_TRIES__ || 0) + 1;
            window.__GDBTU_CLICKED_KB__ = false;
          }
          if (hasCalendar && clicked) {
            return {
              stage: 'CALENDAR_READY_NAVIGATE',
              calendar: resolveSyncMetadata(null, rawCal, config),
              url: '',
            };
          }
          if (clicked) return { stage: 'WAITING_REPORT', href };
        }
        return {
          stage: 'WAITING_HOMEPAGE',
          href,
          fallbackUrl: getTimetableFallbackUrl(urls),
        };
      }

      // Already clicked S203 -> wait for #frmDesk -> #frame_1 -> #frmReport to render
      // Also ensure 个人课表 tab is active if #frmDesk loaded but #frame_1 hasn't
      let hasFrame1 = false;
      try {
        const frmDesk = document.getElementById('frmDesk');
        const deskDoc = frmDesk && frmDesk.contentDocument;
        hasFrame1 = !!(deskDoc && deskDoc.getElementById('frame_1'));
        if (deskDoc && !hasFrame1 && !window.__GDBTU_CLICKED_KB__) {
          const kbLink =
            deskDoc.querySelector('a[title="个人课表"], a[href="#content_1"]') ||
            Array.from(deskDoc.querySelectorAll('a, button, li')).find((el) => {
              const t = String((el && el.textContent) || '').replace(/\s+/g, '').trim();
              return t.includes('个人课表') && t.length <= 12;
            });
          if (kbLink) {
            fireMenuDomClick(pickMenuClickTarget(kbLink));
            window.__GDBTU_CLICKED_KB__ = true;
          }
        }
      } catch (_) {
        // Frame still loading
      }

      // 点了 S203 但个人课表页始终没加载出来：先重置重试一次，再自动直跳
      // 个人课表页，避免一直停在教务首页/“正在后台解析整学期课表”。
      const clickAt = window.__GDBTU_KB_CLICK_AT__ || 0;
      if (!hasFrame1 && clickAt && Date.now() - clickAt > 3500) {
        const tries = window.__GDBTU_KB_CLICK_TRIES__ || 1;
        if (
          tries >= 2 &&
          getTimetableFallbackUrl(urls) &&
          !window.__GDBTU_KB_DIRECT_NAV__
        ) {
          window.__GDBTU_KB_DIRECT_NAV__ = true;
          return { stage: 'NAVIGATE', url: getTimetableFallbackUrl(urls) };
        }
        window.__GDBTU_CLICKED_S203__ = false;
        window.__GDBTU_CLICKED_KB__ = false;
        // 返回 WAITING_REPORT 而不是 WAITING_HOMEPAGE：Dart 侧首页
        // 等待计数到 5 就直接直跳个人课表页，若校历读取已耗掉几轮，
        // 这一帧会抢在重试点击之前直跳（直跳可能过不了青果的
        // Referer/frame 检查），与「先重试一次再直跳」相悖。
        // 下一轮探针走未点击分支重新点菜单。
        return { stage: 'WAITING_REPORT', href };
      }
      return { stage: 'WAITING_REPORT', href };
    }

    // 4. Direct timetable page (`xkjg.wdkb.jsp`) fallback if user navigated there manually
    if (href.includes(urls.pcTimetableMarker || 'xkjg.wdkb.jsp')) {
      let semesterName = semesterNameFromDoc(document) || null;
      if (!semesterName) {
        const semSel =
          document.querySelector('select[name*="xnxq"], select#sel_xnxq, select');
        if (semSel && semSel.selectedOptions && semSel.selectedOptions[0]) {
          const norm = normalizeSemesterName(semSel.selectedOptions[0].textContent.trim());
          if (norm.includes('学年')) semesterName = norm;
        }
      }

      const frmReport = document.getElementById('frmReport');
      const directReportDoc = frmReport && frmReport.contentDocument;
      const listProbe = probeKingoListImport({
        frame1Doc: document,
        reportDoc: directReportDoc,
        fetchWin: window,
        semesterName,
        syncMode,
        urls,
        calendar: window.__GDBTU_CALENDAR__,
        config,
      });
      if (listProbe) {
        if (listProbe.result) return listProbe.result;
        if (listProbe.expired) return { stage: 'LOGIN_REQUIRED', href };
        if (listProbe.pending) return { stage: 'WAITING_REPORT', href };
      }
      // 兜底：列表接口失败时解析页面内已加载的二维课表。
      if (directReportDoc) {
        const parsed = parseKingoReportDocument(directReportDoc);
        if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
          const fallbackMeta = resolveSyncMetadata(
            { semesterName },
            window.__GDBTU_CALENDAR__,
            config
          );
          return finishTimetableResult(
            parsed.courses,
            parsed.unslottedCourses,
            fallbackMeta.semesterName || semesterName || null,
            syncMode,
            urls,
            fallbackMeta
          );
        }
      }
      return { stage: 'WAITING_REPORT', href };
    }

    // 5. Direct report page (`wsxk.xskcb10319.jsp`) in case opened directly
    if (href.includes('wsxk.xskcb10319.jsp')) {
      const parsed = parseKingoReportDocument(document);
      if (parsed.courses.length > 0 || parsed.unslottedCourses.length > 0) {
        const fallbackMeta = resolveSyncMetadata(null, window.__GDBTU_CALENDAR__, config);
        return finishTimetableResult(
          parsed.courses,
          parsed.unslottedCourses,
          fallbackMeta.semesterName || null,
          syncMode,
          urls,
          fallbackMeta
        );
      }
      return { stage: 'WAITING_REPORT', href };
    }

    return { stage: 'LOADING', href, title };
  }

  const api = {
    version: '2026.12.22.1',
    expandWeeks,
    parseCourseBlockHtml,
    parseKingoReportDocument,
    parseKingoListHtml,
    parseKingoListTimeLocationSegment,
    extractKingoListRequestParams,
    normalizeSemesterName,
    buildSemesterName,
    resolveSyncMetadata,
    parseExamTime,
    parseExamLocation,
    parseKingoExamDocument,
    computeSemesterStartMonday,
    extractCalendarFromHomesDocument,
    probeWebViewState,
  };

  root.__GDBTU_PARSER__ = api;
  if (typeof module !== 'undefined' && module.exports) {
    module.exports = api;
  }
})(typeof window !== 'undefined' ? window : globalThis);
