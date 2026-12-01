/// The hand-written word lists the checks read with. One place only.
library;

import 'pytext.dart';

/// A stretch of a cleaned sentence that names an organ or a finding.
typedef Span = ({int start, int end, String name, String text});

List<(RegExp, String)> _table(List<(String, String)> rows) => [for (final (p, name) in rows) (pyRegExp(p), name)];

/// (pattern, organ). Longer or more specific patterns come first; a matched
/// stretch of text is not used twice.
final organPatterns = _table(const [
  (r'\bgall ?bladder\b|\bcholecyst\w*|\bcholelith\w*', 'gallbladder'),
  (r'\bcommon bile duct\b|\bcbd\b|\bbiliary\b|\bihbr\b|\bbile ducts?\b|\bcholedoch\w*', 'bile ducts'),
  (r'\burinary bladder\b|\bbladder\b|\bvesical\b', 'urinary bladder'),
  (r'\bportal vein\b|\bportal\b', 'portal vein'),
  (
    r'\b(?:common |superficial |deep )?femoral vein\b|\bpopliteal vein\b|\bsaphenous\w*|\bcalf veins?\b|\bdeep veins?\b',
    'leg veins'
  ),
  (r'\bcarotid\w*', 'carotid'),
  (r'\baort\w*', 'aorta'),
  (r'\bhepat\w*|\bliver\b', 'liver'),
  (r'\bpancrea\w*', 'pancreas'),
  (r'\bsplen\w*|\bspleen\b', 'spleen'),
  (
    r'\bhydroureteronephrosis\b|\bkidneys?\b|\brenal\b|\bnephr\w*|\bhydronephro\w*|\bpelvicalyceal\b|\bcollecting system\b',
    'kidney'
  ),
  (r'\bureter\w*|\bhydroureter\b|\bvesicoureteric\b', 'ureter'),
  (r'\bprostat\w*', 'prostate'),
  (r'\bseminal vesicles?\b', 'seminal vesicles'),
  (
    r'\btest(?:is|es|icular|icle|icles)\b|\bscrot\w*|\bepididym\w*|\bvaricocele\b|\bpampiniform\b|\bhydrocele\b',
    'scrotum'
  ),
  (r'\buter(?:us|ine)\b|\bendometri(?:um|al)\b|\bmyometri\w*|\bfibroids?\b|\bcervix\b', 'uterus'),
  (r'\bovar\w*|\badnex\w*', 'ovary'),
  (r'\bfet(?:us|al)\b|\bplacent\w*|\bamniotic\b|\bliquor\b|\bgestation\w*|\bsubchorionic\b', 'pregnancy'),
  (r'\bappendi\w*', 'appendix'),
  (
    r'\bbowel\b|\bintestin\w*|\bile(?:um|al)\b|\bjejun\w*|\bcolon\w*|\bc(?:a)?ecum\b|\bduoden\w*|\bsigmoid\b|\brectum\b|\brectal\b',
    'bowel'
  ),
  (
    r'\bperiton\w*|\bascites\b|\bfree fluid\b|\bhemoperitoneum\b|\bpneumoperitoneum\b|\bpouch of douglas\b',
    'peritoneum'
  ),
  (r'\bpleura\w*|\bpneumothorax\b|\bhemothorax\b|\bcostophrenic\b', 'pleura'),
  (r'\blungs?\b|\bpulmonary\b|\bpneumon\w*|\bbronch\w*|\blung fields?\b', 'lung'),
  (r'\bcardi\w*|\bheart\b|\bpericardi\w*|\b(?:left|right) ventric\w*|\batri(?:um|al)\b', 'heart'),
  (r'\bmediastin\w*|\bhilar\b', 'mediastinum'),
  (r'\bpituitary\b|\bsella\w*', 'pituitary'),
  (
    r'\bbrain\b|\bcerebr\w*|\bcerebell\w*|\bintracranial\b|\bventric\w*|\bbasal ganglia\b|\bthalam\w*|\bsubdural\b|\bextradural\b|\bepidural\b|\bparenchyma\w*|\bfrontal\b|\bparietal\b|\btemporal\b|\boccipital\b|\bfrontoparietal\b|\bconvexity\b',
    'brain'
  ),
  (
    r'\bspin(?:e|al)\b|\bvertebr\w*|\bdiscs?\b|\bdisks?\b|\blumbar\b|\bcervical\b|\bdorsal\b|\bcord\b|\bneural foramin\w*',
    'spine'
  ),
  (r'\banterior cruciate\b|\bacl\b', 'anterior cruciate ligament'),
  (r'\bposterior cruciate\b|\bpcl\b', 'posterior cruciate ligament'),
  (r'\bmedial menisc\w*', 'medial meniscus'),
  (r'\blateral menisc\w*', 'lateral meniscus'),
  (r'\bmenisc\w*', 'meniscus'),
  (r'\bcollateral ligaments?\b', 'collateral ligament'),
  (r'\bsupraspinatus\b', 'supraspinatus'),
  (r'\binfraspinatus\b', 'infraspinatus'),
  (r'\bsubscapularis\b', 'subscapularis'),
  (r'\blabr\w*', 'labrum'),
  (r'\bbiceps\b', 'biceps tendon'),
  (r'\brotator cuff\b', 'rotator cuff'),
  (r'\bknee\b|\bcruciate\b|\bpatell\w*', 'knee'),
  (r'\bshoulder\b|\bglenoid\b|\bglenohumeral\b|\bacromio\w*', 'shoulder'),
  (r'\bbreasts?\b|\bmammar\w*|\baxill\w*', 'breast'),
  (r'\bthyroid\b', 'thyroid'),
  (r'\badrenal\w*', 'adrenal'),
  (r'\blymph nodes?\b|\bnodal\b|\blymphaden\w*', 'lymph nodes'),
  (r'\bumbilic\w*|\babdominal wall\b|\binguinal\b', 'abdominal wall'),
  (
    r'\bili(?:um|ac)\b|\bfemur\b|\bfemoral (?:head|neck)\b|\bosseous\b|\bbony\b|\bbones?\b|\bribs?\b|\bhip\b',
    'bone'
  ),
]);

/// (pattern, finding). Words in one group count as the same finding.
final conceptPatterns = _table(const [
  (r'\bfree fluid\b|\bascites\b|\bhemoperitoneum\b|\bcollections?\b', 'fluid'),
  (r'\beffusions?\b|\bhemothorax\b|\bhydrocele\b', 'effusion'),
  (r'\bcalcul\w*|\bstones?\b|\b\w*lithiasis\b|\bappendicolith\b', 'calculus'),
  (r'\bcysts?\b|\bcystic\b', 'cyst'),
  (
    r'\bmass(?:es)?\b|\blesions?\b|\bnodules?\b|\btumou?rs?\b|\b\w*adenomas?\b|\bfibroids?\b|\bneoplas\w*|\bmetasta\w*|\bcarcinoma\b|\bdeposits?\b',
    'mass'
  ),
  (r'\benlarg\w*|\b\w+megaly\b|\bbulky\b', 'enlargement'),
  (r'\bthromb\w*', 'thrombosis'),
  (r'\bh(?:a)?emorrhag\w*|\bh(?:a)?ematomas?\b|\bbleed\w*', 'hemorrhage'),
  (r'\binfarct\w*|\bischemi\w*', 'infarct'),
  (r'\bdilat\w*|\bhydronephrosis\b|\bhydroureter\w*|\bectasia\b', 'dilatation'),
  (r'\b\w{4,}omas?\b', 'mass'),
  (r'\btears?\b|\btorn\b|\bruptur\w*', 'tear'),
  (r'\bfractur\w*', 'fracture'),
  (r'\babscess\w*', 'abscess'),
  (r'\b\w{4,}itis\b|\binflam\w*', 'inflammation'),
  (r'\bstenos\w*|\bnarrowing\b', 'stenosis'),
  (r'\bhernia\w*', 'hernia'),
  (r'\bconsolidation\b|\bopacit\w*', 'opacity'),
  (r'\bpneumothorax\b', 'pneumothorax'),
  (r'\bfatty\b|\bsteatosis\b', 'fatty change'),
  (r'\bvaricoceles?\b|\breflux\w*', 'varicocele'),
  (r'\bthicken\w*', 'thickening'),
  (r'\b(?:o)?edema\b', 'edema'),
  (r'\bobstruct\w*', 'obstruction'),
  (r'\bcalcifi\w*|\bmicrocalcif\w*', 'calcification'),
  (r'\bdisease\b|\bchanges\b|\babnormal\w*|\bpatholog\w*', 'abnormality'),
  (r'\bprotrusion\b|\bbulge\b|\bextrusion\b|\bherniation\b', 'disc herniation'),
  (r'\bshift\b|\bmass effect\b', 'mass effect'),
]);

/// Non-overlapping matches in [c], in text order. Earlier patterns win.
List<Span> handSpans(List<(RegExp, String)> patterns, String c) {
  final out = <Span>[];
  for (final (rx, name) in patterns) {
    for (final m in rx.allMatches(c)) {
      if (out.any((t) => t.start < m.end && m.start < t.end)) continue;
      out.add((start: m.start, end: m.end, name: name, text: m[0]!));
    }
  }
  return out..sort((a, b) => a.start.compareTo(b.start));
}

final negCue = pyRegExp(r'\b(?:no evidence of(?: any)?|no|without|absent|absence of|negative for|free of|nil)\b');
final negAfter = pyRegExp(
    r'\b(?:is|are|was|were)? ?not (?:seen|noted|visuali[sz]ed|identified|dilated|present|detected|compressible|thickened|enlarged)\b|\b(?:is|are) absent\b');
final verb =
    pyRegExp(r'\b(?:is|are|was|were|shows?|show|seen|noted|appears?|measur\w+|demonstrat\w+|reveals?|suggest\w*)\b');
final normal = pyRegExp(r'\b(?:normal|unremarkable)\b');
final contrastAfterNormal = pyRegExp(
    r'\b(?:but|however|except|increased|raised|altered|coarse|heterogeneous|bulky|enlarged|thickened|dilated|reduced|decreased)\b');

/// Words that narrow a finding. "No acute infarct" contradicts only an acute
/// infarct.
final qualifiers = [
  for (final q in const [
    'acute', 'chronic', 'old', 'subacute', 'lacunar', 'territorial', 'full thickness', 'partial thickness', //
    'complete', 'partial', 'suspicious', 'benign', 'malignant', 'significant', 'obstructive', 'simple', //
    'complex', 'displaced', 'active',
  ])
    (q, pyRegExp('\\b$q\\b')),
];

/// Organs that belong to one sex. The second line of each is what the RadLex
/// vocabulary calls them.
const femaleOnly = {
  'uterus', 'ovary', 'pregnancy', //
  'vagina', 'uterine tube', 'cervix of uterus',
};
const maleOnly = {
  'prostate', 'seminal vesicles', 'scrotum', //
  'penis', 'epididymis', 'testis', 'spermatic cord', 'vas deferens',
};

const ileumCues = {
  'terminal', 'bowel', 'loops', 'ileocecal', 'junction', 'cecum', 'jejunum', 'distal', 'ileal', 'obstruction', //
  'mural',
};
const iliumCues = {
  'lytic', 'sclerotic', 'bone', 'iliac', 'fracture', 'crest', 'wing', 'sacroiliac', 'malunion', 'osseous', 'marrow',
};
