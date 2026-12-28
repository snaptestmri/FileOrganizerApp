import Foundation
@testable import FileOrganizerApp

/// The labelled set: invented files with the folder a person would choose.
///
/// Rules for changing it:
/// - Add files the app got wrong, reworded so that they hold nothing private.
/// - Never change an answer to match what a model says.
/// - Do not copy these files into the prompt's examples: the set would then measure nothing.
enum LabelledFiles {
    static let all: [LabelledFile] = [
        // Career
        file("Priya_Nair_CV_2025.pdf", "Priya Nair. Experience: Senior Analyst, Northwind, 2019 to 2025. Education: BSc Economics. Skills: SQL, Python.", "Career", "Resumes"),
        file("resume final v3.docx", "Professional summary. Ten years in logistics operations. Work experience. Education. References on request.", "Career", "Resumes"),
        file("Letter to Contoso hiring team.docx", "Dear Hiring Manager, I am writing to apply for the Operations Lead position advertised on your website.", "Career", "Cover Letters"),
        file("Mid-year feedback 2024.pdf", "Employee self assessment. Goals met. Manager rating: exceeds expectations. Areas for development.", "Career", "Performance Reviews"),
        file("STAR stories.docx", "Tell me about a time you disagreed with your manager. Situation, task, action, result. Practice answers for Thursday's panel.", "Career", "Job Prep"),
        file("system design questions.md", "Common interview questions: design a URL shortener, design a chat app. Notes on how to structure the answer.", "Career", "Job Prep"),
        file("AWS Solutions Architect.pdf", "This certifies that the candidate has successfully passed the exam and is awarded the title. Validation number 8XK2.", "Career", "Certifications"),
        file("Northwind offer.pdf", "We are pleased to offer you the position of Senior Analyst. Your annual base salary will be 95,000 dollars. Start date 3 March.", "Career", "Work"),
        file("employment verification.pdf", "To whom it may concern: this letter confirms that the above named has been employed full time by Contoso since 2018.", "Career", "Work"),
        file("Cohort 7 Week 2 slides.pdf", "Product Management Certificate. Week 2: user research and prioritisation. Assignment due before the live session.", "Career", "PM Courses"),
        file("Official transcript.pdf", "University of Leeds. Bachelor of Science. Modules and grades. Cumulative average 68. Degree awarded July 2014.", "Career", "University"),
        file("Thinking in Systems.epub", nil, "Career", "Books"),
        file("lecture 5 macroeconomics.txt", "Lecture 5. Aggregate demand shifts when... Key terms to revise. Ask tutor about the multiplier.", "Career", "Notes"),

        // Finance
        file("Statement_March_2025.pdf", "Checking account ending 4417. Beginning balance 2,310.55. Deposits and other credits. Withdrawals. Ending balance 1,987.20.", "Finance", "Bank Statements"),
        file("eStatement-0924.pdf", "Savings account summary for the period 1 September to 30 September. Interest paid this period.", "Finance", "Bank Statements"),
        file("document (4).pdf", "Form W-2 Wage and Tax Statement. Employer identification number. Federal income tax withheld.", "Finance", "Taxes"),
        file("2024 return signed.pdf", "Form 1040 U.S. Individual Income Tax Return. Filing status. Adjusted gross income. Refund amount.", "Finance", "Taxes"),
        file("Q3 portfolio summary.pdf", "Brokerage account. Holdings: index funds, bonds. Unrealised gain. Asset allocation as of 30 September.", "Finance", "Investments"),
        file("trade confirmation.pdf", "You bought 12 shares of VTI at 268.40. Settlement date. Commission 0.00.", "Finance", "Investments"),
        file("electricity april.pdf", "Your electricity charges. Meter reading. Amount due 84.12. Please pay by 22 April to avoid a late fee.", "Finance", "Bills"),
        file("INV-20931.pdf", "Invoice for plumbing work. Labour 3 hours. Parts. Total due within 30 days.", "Finance", "Bills"),
        file("order 114-558.pdf", "Thank you for your purchase. Items: desk lamp. Paid with card ending 0042. Order total 39.99.", "Finance", "Receipts"),
        file("scan0007.pdf", "HARDWARE STORE. Paint 24.99. Brush 6.50. Subtotal. Sales tax. VISA approved. Thank you, come again.", "Finance", "Receipts"),

        // Legal
        file("I-797 notice.pdf", "Notice of Action. Petition for a nonimmigrant worker. Receipt number. The above petition has been approved.", "Legal", "Immigration"),
        file("DS-160 confirmation.pdf", "Online nonimmigrant visa application confirmation. Location selected: Consulate General. Bring this page to your interview.", "Legal", "Immigration"),
        file("Summons.pdf", "Superior Court. Plaintiff versus defendant. You are being sued. You have 30 days to file a written response with this court.", "Legal", "Court Cases"),
        file("Hearing notice 14 June.pdf", "Small claims court. Case number 25-1187. A hearing on the claim has been scheduled in department 4.", "Legal", "Court Cases"),
        file("letters of administration.pdf", "In the matter of the estate of the deceased. The court appoints the administrator of the estate.", "Legal", "Probate"),
        file("sworn statement.pdf", "Affidavit. I, being duly sworn, declare under penalty of perjury that the facts stated here are true.", "Legal", "Evidence"),
        file("mutual NDA.docx", "Mutual Non-Disclosure Agreement between the parties. Confidential information. Term of two years. Governing law.", "Legal", "Contracts"),
        file("freelance agreement signed.pdf", "Services agreement. The contractor shall deliver the work described in schedule A. Payment terms. Termination.", "Legal", "Contracts"),

        // Personal
        file("blood panel results.pdf", "Laboratory report. Haemoglobin 14.1. Cholesterol total 182. Reference range. Ordered by your physician.", "Personal", "Health"),
        file("visit summary.pdf", "After visit summary. Reason for visit: knee pain. Medications. Follow up with physiotherapy in 6 weeks.", "Personal", "Health"),
        file("drivers license front.pdf", "Driver license. Class C. Date of birth. Expires 2029.", "Personal", "Identity"),
        file("SSN card copy.pdf", "Social Security. This number has been established for the person named.", "Personal", "Identity"),
        file("auto policy declarations.pdf", "Policy declarations page. Covered vehicles. Bodily injury liability. Collision deductible 500. Premium.", "Personal", "Insurance"),
        file("renters coverage 2025.pdf", "Renters insurance policy. Personal property coverage 30,000. Policy period one year.", "Personal", "Insurance"),
        file("apartment 12B move in.pdf", "Residential tenancy. Monthly rent 1,850 payable on the first. Security deposit. Landlord and tenant.", "Personal", "Rent"),
        file("packing list.txt", "Socks, charger, sunscreen, passport, book for the plane, swimsuits.", "Personal", "General"),
        file("lentil soup.docx", "Ingredients: red lentils, onion, cumin, lemon. Simmer for 25 minutes. Serves four.", "Personal", "General"),

        // Media
        file("PXL_20250611_183012.jpg", nil, "Media", "Photos"),
        file("beach sunset.heic", nil, "Media", "Photos"),
        file("birthday party.mov", nil, "Media", "Videos"),
        file("voice memo 12.m4a", nil, "Media", "Audio"),
        file("Screen Shot 2025-02-02 at 9.14.02 AM.png", nil, "Media", "Screenshots"),
        file("checkout screen mockup v2.png", nil, "Media", "App UI"),
        file("poster illustration.psd", nil, "Media", "Creative"),

        // Projects
        file("rename_photos.py", "import os\nfor name in os.listdir('.'):\n    os.rename(name, name.lower())", "Projects", "Code"),
        file("site.css", "body { margin: 0; font-family: sans-serif; }", "Projects", "Code"),
        file("logo icon set.svg", nil, "Projects", "Assets"),
        file("react-starter-template.zip", nil, "Projects", "Scaffold"),
    ]

    private static func file(_ name: String, _ text: String?, _ category: String, _ subfolder: String) -> LabelledFile {
        let ns = name as NSString
        return LabelledFile(
            metadata: FileMetadata(
                fileName: name, fileExtension: ns.pathExtension, fileNameWithoutExtension: ns.deletingPathExtension,
                fullPath: nil, parentFolder: "Downloads", fileSize: 48_000, fileSizeFormatted: "48 KB",
                creationDate: nil, modificationDate: nil, fileType: nil, mimeType: nil,
                isDirectory: false, isHidden: false, isPackage: false,
                contentPreview: text, hasTextContent: text != nil, siblingFiles: nil, folderDepth: 1,
                commonPatterns: [], isProjectDirectory: false,
                hasTemporalName: ClassificationConstants.hasTemporalPrefix(name),
                detectedIntent: FileMetadata.detectIntent(from: name, parentFolder: "Downloads"),
                author: nil, keywords: nil, whereFrom: nil
            ),
            expected: ExpectedLabel(expectedCategory: category, expectedSubfolder: subfolder)
        )
    }
}
