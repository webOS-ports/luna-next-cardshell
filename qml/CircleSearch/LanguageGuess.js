/*
 * Copyright (C) 2026 The LuneOS Project
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

/*
 * Which language a text is in, without sending it anywhere: by its script, or
 * for the Latin one by its most common words and its own letters. Empty when
 * that does not tell, which is the usual answer for a name or a single word.
 */

.pragma library

// Without accents, as text recognition often loses them. Words that several of
// these languages share count for each of them, and so decide nothing.
var commonWords = {
    en: "the and of to is in that it for you was with on are this be have from or not your what all were we when can there an which their will if how our has more who they but by at as so do my",
    es: "el la los las de del que y en un una es por con para no se su lo como mas pero sus al este esta son cuando muy sin sobre tambien hasta hay donde quien desde todo nos ya usted tu mi si",
    fr: "le la les de des du et un une est en que qui dans pour pas sur au aux avec ce cette il elle nous vous je ne se son sa ses plus par sont mais ou votre notre etre tout comme fait tres",
    de: "der die das und ist in den von zu mit sich des auf fur nicht ein eine einen einem einer dem auch als an es im wir ihr sie ich aus bei nach wird sind oder uber nur wie noch zum zur haben kann mehr",
    it: "il lo la gli le di del della dei delle che e un una in per con non sono si da al alla nel nella piu come ma anche questo questa ho ha sei tuo suo loro tutto quando dove molto essere",
    pt: "o a os as de do da dos das que e em um uma para com nao no na nos nas por se mais como mas foi ao ele ela seu sua ou ser quando muito ja tambem voce esta isso pelo pela sao tem",
    nl: "de het een en van ik is dat niet in op te zijn met voor aan er om ook als dan maar bij nog uit naar je jij wij we hij zij deze dit die wordt worden heeft hebben kan meer geen over door uw onze wat",
    pl: "i w z na do nie sie jest to ze o jak ale po co za od przez przy dla czy tak tylko byc byl juz lub oraz jego jej ich moze sa ten tego ktory ktore prosze pan pani",
    tr: "ve bir bu da de icin ile ne o cok daha gibi var ben sen biz siz mi ama en kadar olarak sonra her yok degil olan veya ya ki nasil hayir evet lutfen",
    sv: "och att det i en jag ar som pa den med for inte till ett av om har de han hon vi du kan sig men var fran eller nar ska skulle efter mycket ocksa mig dig alla vid",
    da: "og at det i en jeg er som pa den med for ikke til et af om har de han hun vi du kan sig men var fra eller nar skal skulle efter meget ogsa mig dig alle ved blev hvad hvor noget",
    no: "og at det i en jeg er som pa den med for ikke til et av om har de han hun vi du kan seg men var fra eller nar skal skulle etter mye ogsa meg deg alle ved ble hva hvor noe",
    fi: "ja on ei se etta han oli mutta en ovat kun niin kuin myos tai joka mina sina me te he ole tama taman jos vain nyt mita kanssa voi olla sen",
    cs: "a je se v na ze to s z do o k i ale jako za by pro jsem jsou byl jeho nebo si co tak ve po uz jen jak kdyz pri ktery ktera ktere podle neni",
    id: "yang dan di ini itu dengan untuk tidak dari dalam akan pada juga saya ke karena ada kami anda mereka bisa sudah atau oleh lebih kita sebagai adalah telah dapat",
    vi: "va la cua co khong cac mot cho duoc trong nguoi voi nhung toi nay da den khi ban o tu ve ra phai lam cung se nhu vao"
};

// Letters that among these languages only the one has
var ownLetters = {
    es: /[ñ¿¡]/i, de: /ß/, pl: /[łąęśźżń]/i, tr: /[ğış]|İ/, cs: /[řěů]/i,
    vi: /[ơưđạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]/i
};

function countOf(text, letters) {
    return (text.match(letters) || []).length;
}

function byScript(text) {
    if (/[\u3040-\u30ff]/.test(text))
        return "ja";
    if (/[\uac00-\ud7af]/.test(text))
        return "ko";
    if (/[\u4e00-\u9fff]/.test(text))
        return countOf(text, /[\u4e00-\u9fff]/g) >= 4 ? "zh" : ""; // or a word of Japanese
    if (/[\u0e00-\u0e7f]/.test(text))
        return "th";
    if (/[\u0370-\u03ff]/.test(text))
        return "el";
    if (/[\u0600-\u06ff]/.test(text))
        return /[\u067e\u0686\u0698\u06a9\u06af\u06cc\u06d2]/.test(text) ? "" : "ar"; // Persian, Urdu
    if (/[\u0900-\u097f]/.test(text)) // or Marathi, or Nepali
        return /(^|\s)(है|हैं|का|के|की|में|और|नहीं|से|को)(?=\s|।|$)/.test(text) ? "hi" : "";
    if (/[іїєґ]/i.test(text))
        return "uk";
    return /[ыэё]/i.test(text) ? "ru" : ""; // or Bulgarian, or Serbian
}

function guess(text) {
    text = String(text || "").replace(/https?:\/\/\S+|\S+@\S+/g, " ");

    var latin = countOf(text, /[a-z\u00c0-\u024f\u1e00-\u1eff]/gi);
    var other = countOf(text, /[\u0370-\u06ff\u0900-\u0e7f\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]/g);
    if (other > latin / 2)
        return byScript(text);

    var words = text.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
                    .replace(/ı/g, "i").split(/[^a-zß-ɏ]+/).filter(function (word) { return word !== ""; });
    var best = "", most = 0, next = 0;
    for (var code in commonWords) {
        var common = commonWords[code].split(" ");
        var score = words.filter(function (word) { return common.indexOf(word) >= 0; }).length;
        if (ownLetters[code] && ownLetters[code].test(text))
            score += 2;
        if (score > most) {
            next = most;
            most = score;
            best = code;
        } else if (score > next) {
            next = score;
        }
    }
    // Two signs of it, and clearly more than of any other
    return most >= 2 && most >= next * 1.3 ? best : "";
}
